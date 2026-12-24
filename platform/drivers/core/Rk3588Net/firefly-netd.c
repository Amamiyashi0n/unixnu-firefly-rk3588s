// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-netd.c: Native macOS Sequoia XNU utun Layer-3 IPv4 Tunnel & SCDynamicStore DNS Daemon
// Runs under PID 1 (/sbin/launchd) via /Library/LaunchDaemons/org.unixnu.firefly.netd.plist

#include <CoreFoundation/CoreFoundation.h>
#include <arpa/inet.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <net/if.h>
#include <net/if_utun.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/kern_control.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sys_domain.h>
#include <mach/mach.h>
#include <mach/task_special_ports.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

#define NETD_PORT      17358
#define NETD_LOCAL_IP  "10.241.0.2"
#define NETD_GW_IP     "10.241.0.1"
#define NETD_MTU       1500
#define RING_CAP       262144

typedef const void *SCDynamicStoreRef_t;
typedef SCDynamicStoreRef_t (*fn_SCDynamicStoreCreate)(CFAllocatorRef, CFStringRef, void *, void *);
typedef Boolean (*fn_SCDynamicStoreSetValue)(SCDynamicStoreRef_t, CFStringRef, CFPropertyListRef);
typedef Boolean (*fn_SCDynamicStoreRemoveValue)(SCDynamicStoreRef_t, CFStringRef);

static SCDynamicStoreRef_t g_sc_store = NULL;
static fn_SCDynamicStoreSetValue g_sc_set = NULL;
static fn_SCDynamicStoreRemoveValue g_sc_rm = NULL;

static int attach_configd_bootstrap(void) {
    for (int tries = 0; tries < 30; tries++) {
        int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0 };
        size_t len = 0;
        pid_t donor = 0;
        if (sysctl(mib, 3, NULL, &len, NULL, 0) == 0 && len > 0) {
            struct kinfo_proc *procs = (struct kinfo_proc *)malloc(len);
            if (procs) {
                if (sysctl(mib, 3, procs, &len, NULL, 0) == 0) {
                    size_t cnt = len / sizeof(struct kinfo_proc);
                    for (size_t i = 0; i < cnt; i++) {
                        if (strcmp(procs[i].kp_proc.p_comm, "configd") == 0) {
                            donor = procs[i].kp_proc.p_pid;
                            break;
                        }
                    }
                }
                free(procs);
            }
        }
        if (donor > 0) {
            mach_port_t dtask = MACH_PORT_NULL, dbs = MACH_PORT_NULL;
            if (task_for_pid(mach_task_self(), donor, &dtask) == KERN_SUCCESS) {
                int ok = 0;
                if (task_get_special_port(dtask, TASK_BOOTSTRAP_PORT, &dbs) == KERN_SUCCESS && dbs != MACH_PORT_NULL) {
                    task_set_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, dbs);
                    unsetenv("XPC_NULL_BOOTSTRAP");
                    unsetenv("XPC_SERVICES_UNAVAILABLE");
                    ok = 1;
                }
                mach_port_deallocate(mach_task_self(), dtask);
                if (ok) return 1;
            }
        }
        usleep(500000);
    }
    return 0;
}

static void set_nonblock_cloexec(int fd) {
    int fl = fcntl(fd, F_GETFL, 0);
    if (fl >= 0) fcntl(fd, F_SETFL, fl | O_NONBLOCK);
    int fdfl = fcntl(fd, F_GETFD, 0);
    if (fdfl >= 0) fcntl(fd, F_SETFD, fdfl | FD_CLOEXEC);
}

static int open_utun_interface(char *ifname_out, size_t ifname_cap) {
    int fd = socket(PF_SYSTEM, SOCK_DGRAM, SYSPROTO_CONTROL);
    if (fd < 0) return -1;
    struct ctl_info ci;
    memset(&ci, 0, sizeof(ci));
    strlcpy(ci.ctl_name, UTUN_CONTROL_NAME, sizeof(ci.ctl_name));
    if (ioctl(fd, CTLIOCGINFO, &ci) < 0) {
        close(fd);
        return -1;
    }
    struct sockaddr_ctl sc;
    memset(&sc, 0, sizeof(sc));
    sc.sc_len = sizeof(sc);
    sc.sc_family = AF_SYSTEM;
    sc.ss_sysaddr = AF_SYS_CONTROL;
    sc.sc_id = ci.ctl_id;
    sc.sc_unit = 1; /* Deterministically claim utun0 for USB SLIRP fallback */
    if (connect(fd, (struct sockaddr *)&sc, sizeof(sc)) < 0) {
        sc.sc_unit = 0; /* Fallback to auto-assigned unit if utun0 is busy */
        if (connect(fd, (struct sockaddr *)&sc, sizeof(sc)) < 0) {
            close(fd);
            return -1;
        }
    }
    socklen_t len = (socklen_t)ifname_cap;
    if (getsockopt(fd, SYSPROTO_CONTROL, UTUN_OPT_IFNAME, ifname_out, &len) < 0) {
        close(fd);
        return -1;
    }
    set_nonblock_cloexec(fd);
    return fd;
}

static int wifi_sta_is_connected(void) {
    FILE *f = fopen("/private/var/run/firefly-wifi-sta.json", "r");
    if (!f) return 0;
    char buf[256];
    size_t n = fread(buf, 1, sizeof(buf) - 1, f);
    fclose(f);
    buf[n] = '\0';
    return strstr(buf, "\"state\":\"connected\"") != NULL;
}

static void ensure_sc_store(void) {
    if (g_sc_store) return;
    void *h = dlopen("/System/Library/Frameworks/SystemConfiguration.framework/SystemConfiguration", RTLD_LAZY);
    if (!h) return;
    fn_SCDynamicStoreCreate fn_create = (fn_SCDynamicStoreCreate)dlsym(h, "SCDynamicStoreCreate");
    g_sc_set = (fn_SCDynamicStoreSetValue)dlsym(h, "SCDynamicStoreSetValue");
    g_sc_rm  = (fn_SCDynamicStoreRemoveValue)dlsym(h, "SCDynamicStoreRemoveValue");
    if (fn_create && g_sc_set) {
        g_sc_store = fn_create(NULL, CFSTR("org.unixnu.firefly.netd"), NULL, NULL);
    }
}

static void configure_routes_and_dns(const char *ifname, int *sc_ok_out) {
    char cmd[512];
    snprintf(cmd, sizeof(cmd),
             "/sbin/ifconfig %s inet %s %s netmask 255.255.255.252 mtu %d up >/dev/null 2>&1",
             ifname, NETD_LOCAL_IP, NETD_GW_IP, NETD_MTU);
    system(cmd);
    /* Never clobber default route, resolv.conf, or global SCDynamicStore when Firefly Wi-Fi is online;
       also drop any stale unreachable utun0 DNS entry so scutil --dns stays clean. */
    if (wifi_sta_is_connected()) {
        ensure_sc_store();
        if (g_sc_store && g_sc_rm) {
            (void)g_sc_rm(g_sc_store, CFSTR("State:/Network/Service/org.unixnu.firefly.utun/DNS"));
            (void)g_sc_rm(g_sc_store, CFSTR("Setup:/Network/Service/org.unixnu.firefly.utun/DNS"));
            (void)g_sc_rm(g_sc_store, CFSTR("State:/Network/Service/org.unixnu.firefly.utun/IPv4"));
        }
        *sc_ok_out = 1;
        return;
    }
    system("/sbin/route -n add -net default " NETD_GW_IP " >/dev/null 2>&1 || /sbin/route -n change -net default " NETD_GW_IP " >/dev/null 2>&1 || true");

    FILE *rf = fopen("/private/var/run/resolv.conf.tmp", "w");
    if (rf) {
        fprintf(rf, "nameserver %s\noptions timeout:2 attempts:2\n", NETD_GW_IP);
        fclose(rf);
        chmod("/private/var/run/resolv.conf.tmp", 0644);
        rename("/private/var/run/resolv.conf.tmp", "/private/var/run/resolv.conf");
    }

    ensure_sc_store();

    int sc_ok = 0;
    if (g_sc_store && g_sc_set) {
        CFStringRef gw = CFSTR(NETD_GW_IP);
        CFStringRef lip = CFSTR(NETD_LOCAL_IP);
        CFStringRef if_cf = CFStringCreateWithCString(NULL, ifname, kCFStringEncodingUTF8);
        CFStringRef empty_dom = CFSTR("");

        const void *dns_addrs[1] = { gw };
        const void *match_doms[1] = { empty_dom };
        CFArrayRef dns_arr = CFArrayCreate(NULL, dns_addrs, 1, &kCFTypeArrayCallBacks);
        CFArrayRef dom_arr = CFArrayCreate(NULL, match_doms, 1, &kCFTypeArrayCallBacks);

        const void *dns_keys[2] = { CFSTR("ServerAddresses"), CFSTR("SupplementalMatchDomains") };
        const void *dns_vals[2] = { dns_arr, dom_arr };
        CFDictionaryRef dns_dict = CFDictionaryCreate(NULL, dns_keys, dns_vals, 2,
                                                      &kCFTypeDictionaryKeyCallBacks,
                                                      &kCFTypeDictionaryValueCallBacks);

        const void *ip_addrs[1] = { lip };
        const void *dst_addrs[1] = { gw };
        CFArrayRef ip_arr = CFArrayCreate(NULL, ip_addrs, 1, &kCFTypeArrayCallBacks);
        CFArrayRef dst_arr = CFArrayCreate(NULL, dst_addrs, 1, &kCFTypeArrayCallBacks);

        const void *ip_keys[6] = {
            CFSTR("Addresses"), CFSTR("DestAddresses"), CFSTR("InterfaceName"),
            CFSTR("Router"), CFSTR("PrimaryInterface"), CFSTR("PrimaryService")
        };
        const void *ip_vals[6] = {
            ip_arr, dst_arr, if_cf, gw, if_cf, CFSTR("org.unixnu.firefly.utun")
        };
        CFDictionaryRef ip_dict = CFDictionaryCreate(NULL, ip_keys, ip_vals, 6,
                                                     &kCFTypeDictionaryKeyCallBacks,
                                                     &kCFTypeDictionaryValueCallBacks);

        Boolean b1 = g_sc_set(g_sc_store, CFSTR("State:/Network/Service/org.unixnu.firefly.utun/IPv4"), ip_dict);
        Boolean b2 = g_sc_set(g_sc_store, CFSTR("State:/Network/Service/org.unixnu.firefly.utun/DNS"), dns_dict);
        Boolean b3 = g_sc_set(g_sc_store, CFSTR("Setup:/Network/Service/org.unixnu.firefly.utun/DNS"), dns_dict);
        Boolean b4 = g_sc_set(g_sc_store, CFSTR("State:/Network/Global/IPv4"), ip_dict);
        Boolean b5 = g_sc_set(g_sc_store, CFSTR("State:/Network/Global/DNS"), dns_dict);
        sc_ok = (b1 && b2 && b3 && b4 && b5) ? 1 : 0;

        CFRelease(ip_dict);
        CFRelease(dst_arr);
        CFRelease(ip_arr);
        CFRelease(dns_dict);
        CFRelease(dom_arr);
        CFRelease(dns_arr);
        CFRelease(if_cf);
    }
    *sc_ok_out = sc_ok;
    system("/usr/sbin/scutil --dns > /private/var/run/firefly-netd.dns.tmp 2>&1 && mv -f /private/var/run/firefly-netd.dns.tmp /private/var/run/firefly-netd.dns");
}

static void write_status_json(const char *ifname, int link_up, int sc_ok,
                              uint64_t rx_pkts, uint64_t rx_bytes,
                              uint64_t tx_pkts, uint64_t tx_bytes) {
    FILE *f = fopen("/private/var/run/firefly-netd.json.tmp", "w");
    if (!f) return;
    fprintf(f,
            "{\"ifname\":\"%s\",\"local_ip\":\"%s\",\"gw_ip\":\"%s\",\"mtu\":%d,"
            "\"port\":%d,\"link_up\":%d,\"sc_dns_ok\":%d,\"pid\":%d,"
            "\"rx_pkts\":%llu,\"rx_bytes\":%llu,\"tx_pkts\":%llu,\"tx_bytes\":%llu}\n",
            ifname, NETD_LOCAL_IP, NETD_GW_IP, NETD_MTU, NETD_PORT, link_up, sc_ok, (int)getpid(),
            (unsigned long long)rx_pkts, (unsigned long long)rx_bytes,
            (unsigned long long)tx_pkts, (unsigned long long)tx_bytes);
    fclose(f);
    chmod("/private/var/run/firefly-netd.json.tmp", 0644);
    rename("/private/var/run/firefly-netd.json.tmp", "/private/var/run/firefly-netd.json");
}

int main(int argc, char **argv) {
    (void)argc;
    signal(SIGPIPE, SIG_IGN);
    if (!getenv("FIREFLY_NETD_BS") && geteuid() == 0) {
        if (attach_configd_bootstrap()) {
            setenv("FIREFLY_NETD_BS", "1", 1);
            execv(argv[0], argv);
        }
    }

    char ifname[IFNAMSIZ];
    memset(ifname, 0, sizeof(ifname));
    int utun_fd = -1;
    while (utun_fd < 0) {
        utun_fd = open_utun_interface(ifname, sizeof(ifname));
        if (utun_fd < 0) sleep(1);
    }

    int listen_fd = socket(AF_INET, SOCK_STREAM, 0);
    if (listen_fd < 0) return 1;
    set_nonblock_cloexec(listen_fd);
    int one = 1;
    setsockopt(listen_fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in sin;
    memset(&sin, 0, sizeof(sin));
    sin.sin_len = sizeof(sin);
    sin.sin_family = AF_INET;
    sin.sin_port = htons(NETD_PORT);
    sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(listen_fd, (struct sockaddr *)&sin, sizeof(sin)) < 0) return 1;
    if (listen(listen_fd, 4) < 0) return 1;

    int sc_ok = 0;
    configure_routes_and_dns(ifname, &sc_ok);
    int yielded_to_wifi = wifi_sta_is_connected();

    uint8_t *rx_buf = (uint8_t *)malloc(RING_CAP);
    uint8_t *tx_buf = (uint8_t *)malloc(RING_CAP);
    if (!rx_buf || !tx_buf) return 1;
    size_t rx_len = 0, tx_off = 0, tx_len = 0;

    int client_fd = -1;
    uint64_t rx_pkts = 0, rx_bytes = 0, tx_pkts = 0, tx_bytes = 0;
    time_t last_stat = 0, last_dns_chk = time(NULL);
    int dirty = 1;

    write_status_json(ifname, 0, sc_ok, 0, 0, 0, 0);
    fprintf(stderr, "[firefly-netd] online if=%s ip=%s->%s port=%d sc_dns_ok=%d\n",
            ifname, NETD_LOCAL_IP, NETD_GW_IP, NETD_PORT, sc_ok);

    for (;;) {
        struct pollfd pfds[3];
        int nfds = 0;
        int idx_listen = nfds++;
        pfds[idx_listen].fd = listen_fd;
        pfds[idx_listen].events = POLLIN;
        pfds[idx_listen].revents = 0;

        int idx_utun = nfds++;
        pfds[idx_utun].fd = utun_fd;
        pfds[idx_utun].events = (client_fd < 0 || (RING_CAP - tx_len) >= 4096) ? POLLIN : 0;
        pfds[idx_utun].revents = 0;

        int idx_cli = -1;
        if (client_fd >= 0) {
            idx_cli = nfds++;
            pfds[idx_cli].fd = client_fd;
            pfds[idx_cli].events = 0;
            if (rx_len < RING_CAP - 4096) pfds[idx_cli].events |= POLLIN;
            if (tx_len > tx_off) pfds[idx_cli].events |= POLLOUT;
            pfds[idx_cli].revents = 0;
        }

        int prc = poll(pfds, (nfds_t)nfds, 1000);
        if (prc < 0 && errno == EINTR) continue;

        if (pfds[idx_listen].revents & POLLIN) {
            int nfd = accept(listen_fd, NULL, NULL);
            if (nfd >= 0) {
                set_nonblock_cloexec(nfd);
                int nodelay = 1, sz = 262144;
                setsockopt(nfd, IPPROTO_TCP, TCP_NODELAY, &nodelay, sizeof(nodelay));
                setsockopt(nfd, SOL_SOCKET, SO_RCVBUF, &sz, sizeof(sz));
                setsockopt(nfd, SOL_SOCKET, SO_SNDBUF, &sz, sizeof(sz));
                if (client_fd >= 0) close(client_fd);
                client_fd = nfd;
                rx_len = 0; tx_off = 0; tx_len = 0;
                configure_routes_and_dns(ifname, &sc_ok);
                dirty = 1;
            }
        }

        if (idx_cli >= 0 && (pfds[idx_cli].revents & (POLLERR | POLLHUP | POLLNVAL))) {
            close(client_fd);
            client_fd = -1;
            rx_len = 0; tx_off = 0; tx_len = 0;
            dirty = 1;
        }

        if (idx_cli >= 0 && client_fd >= 0 && (pfds[idx_cli].revents & POLLIN)) {
            ssize_t n = read(client_fd, rx_buf + rx_len, RING_CAP - rx_len);
            if (n <= 0) {
                if (n == 0 || (errno != EAGAIN && errno != EINTR)) {
                    close(client_fd);
                    client_fd = -1;
                    rx_len = 0; tx_off = 0; tx_len = 0;
                    dirty = 1;
                }
            } else {
                rx_len += (size_t)n;
                size_t pos = 0;
                uint8_t uframe[2048];
                uint32_t af_be = htonl(AF_INET);
                memcpy(uframe, &af_be, 4);
                while (rx_len - pos >= 4) {
                    if (rx_buf[pos] != 0x46 || rx_buf[pos + 1] != 0x4e) {
                        // Framing desync: drop connection cleanly
                        close(client_fd);
                        client_fd = -1;
                        rx_len = 0; tx_off = 0; tx_len = 0;
                        pos = 0;
                        dirty = 1;
                        break;
                    }
                    uint16_t plen = ((uint16_t)rx_buf[pos + 2] << 8) | rx_buf[pos + 3];
                    if (plen > 1600) {
                        close(client_fd);
                        client_fd = -1;
                        rx_len = 0; tx_off = 0; tx_len = 0;
                        pos = 0;
                        dirty = 1;
                        break;
                    }
                    if (rx_len - pos < (size_t)(4 + plen)) break;
                    if (plen >= 20) {
                        memcpy(uframe + 4, rx_buf + pos + 4, plen);
                        ssize_t wn = write(utun_fd, uframe, 4 + plen);
                        if (wn == (ssize_t)(4 + plen)) {
                            rx_pkts++;
                            rx_bytes += plen;
                            dirty = 1;
                        }
                    }
                    pos += 4 + plen;
                }
                if (client_fd >= 0 && pos > 0) {
                    if (pos < rx_len) memmove(rx_buf, rx_buf + pos, rx_len - pos);
                    rx_len -= pos;
                }
            }
        }

        if (pfds[idx_utun].revents & POLLIN) {
            uint8_t upkt[2048];
            for (int burst = 0; burst < 32; burst++) {
                if (client_fd >= 0 && (RING_CAP - tx_len) < 2048) {
                    if (tx_off > 0) {
                        memmove(tx_buf, tx_buf + tx_off, tx_len - tx_off);
                        tx_len -= tx_off;
                        tx_off = 0;
                    }
                    if ((RING_CAP - tx_len) < 2048) break;
                }
                ssize_t un = read(utun_fd, upkt, sizeof(upkt));
                if (un <= 0) break;
                if (client_fd < 0 || un < 24 || un > 1604) continue;
                uint32_t af_be = 0;
                memcpy(&af_be, upkt, 4);
                if (ntohl(af_be) != AF_INET || ((upkt[4] >> 4) != 4)) continue;
                uint16_t plen = (uint16_t)(un - 4);
                tx_buf[tx_len] = 0x46;
                tx_buf[tx_len + 1] = 0x4e;
                tx_buf[tx_len + 2] = (uint8_t)(plen >> 8);
                tx_buf[tx_len + 3] = (uint8_t)(plen & 0xff);
                memcpy(tx_buf + tx_len + 4, upkt + 4, plen);
                tx_len += 4 + plen;
                tx_pkts++;
                tx_bytes += plen;
                dirty = 1;
            }
        }

        if (client_fd >= 0 && tx_len > tx_off) {
            ssize_t wn = write(client_fd, tx_buf + tx_off, tx_len - tx_off);
            if (wn < 0) {
                if (errno != EAGAIN && errno != EINTR) {
                    close(client_fd);
                    client_fd = -1;
                    rx_len = 0; tx_off = 0; tx_len = 0;
                    dirty = 1;
                }
            } else if (wn > 0) {
                tx_off += (size_t)wn;
                if (tx_off == tx_len) { tx_off = 0; tx_len = 0; }
            }
        }

        time_t now = time(NULL);
        if (now - last_dns_chk >= 4) {
            last_dns_chk = now;
            int wifi_up = wifi_sta_is_connected();
            if (wifi_up && !yielded_to_wifi) {
                yielded_to_wifi = 1;
                ensure_sc_store();
                if (g_sc_store && g_sc_rm) {
                    (void)g_sc_rm(g_sc_store, CFSTR("State:/Network/Service/org.unixnu.firefly.utun/DNS"));
                    (void)g_sc_rm(g_sc_store, CFSTR("Setup:/Network/Service/org.unixnu.firefly.utun/DNS"));
                    (void)g_sc_rm(g_sc_store, CFSTR("State:/Network/Service/org.unixnu.firefly.utun/IPv4"));
                }
            } else if (!wifi_up && yielded_to_wifi) {
                yielded_to_wifi = 0;
                configure_routes_and_dns(ifname, &sc_ok);
            } else if (!sc_ok) {
                configure_routes_and_dns(ifname, &sc_ok);
            }
        }
        if (dirty && now != last_stat) {
            last_stat = now;
            dirty = 0;
            write_status_json(ifname, client_fd >= 0 ? 1 : 0, sc_ok,
                              rx_pkts, rx_bytes, tx_pkts, tx_bytes);
        }
    }
    return 0;
}
