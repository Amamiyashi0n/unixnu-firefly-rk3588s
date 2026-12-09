// Minimal native macOS ARM64 ADB daemon over /dev/firefly_adb
// Supports CNXN, shell: (interactive PTY & command with strict FD_CLOEXEC),
// sync: (STAT/SEND/RECV/LIST), tcp:<port> (USB High-Speed port forwarding), reboot:

#include <arpa/inet.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <mach/mach.h>
#include <mach/task_special_ports.h>
#include <sys/sysctl.h>
#include <unistd.h>
#include <util.h>

#define A_SYNC 0x434e5953u
#define A_CNXN 0x4e584e43u
#define A_OPEN 0x4e45504fu
#define A_OKAY 0x59414b4fu
#define A_CLSE 0x45534c43u
#define A_WRTE 0x45545257u

#define ADB_VERSION 0x01000001u
#define ADB_MAXDATA 16384u

#define ID_STAT 0x54415453u
#define ID_LIST 0x5453494cu
#define ID_SEND 0x444e4553u
#define ID_RECV 0x56434552u
#define ID_DENT 0x544e4544u
#define ID_DONE 0x454e4f44u
#define ID_DATA 0x41544144u
#define ID_OKAY 0x59414b4fu
#define ID_FAIL 0x4c494146u
#define ID_QUIT 0x54495551u

struct __attribute__((packed)) adb_msg {
    uint32_t command;
    uint32_t arg0;
    uint32_t arg1;
    uint32_t data_length;
    uint32_t data_check;
    uint32_t magic;
};

#define MAX_STREAMS 32

typedef struct {
    int active;
    uint32_t local_id;
    uint32_t remote_id;
    int in_fd;      // write incoming WRTE data here
    int out_fd;     // read outgoing data from here (for shell/tcp)
    pid_t pid;
    pthread_mutex_t mu;
    pthread_cond_t cv;
    int ready_to_send;
    int closed;
} stream_t;

static int g_usb_fd = -1;
static pthread_mutex_t g_tx_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t g_streams_mu = PTHREAD_MUTEX_INITIALIZER;
static stream_t g_streams[MAX_STREAMS];
static uint32_t g_next_id = 1;

static void attach_system_bootstrap_if_available(void) {
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0 };
    size_t len = 0;
    if (sysctl(mib, 3, NULL, &len, NULL, 0) != 0 || len == 0) return;
    struct kinfo_proc *procs = (struct kinfo_proc *)malloc(len);
    if (!procs) return;
    pid_t donor = 0;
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
    if (donor <= 0) return;
    mach_port_t dtask = MACH_PORT_NULL, dbs = MACH_PORT_NULL;
    if (task_for_pid(mach_task_self(), donor, &dtask) == KERN_SUCCESS) {
        if (task_get_special_port(dtask, TASK_BOOTSTRAP_PORT, &dbs) == KERN_SUCCESS && dbs != MACH_PORT_NULL) {
            task_set_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, dbs);
            unsetenv("XPC_NULL_BOOTSTRAP");
            unsetenv("XPC_SERVICES_UNAVAILABLE");
        }
        mach_port_deallocate(mach_task_self(), dtask);
    }
}

static void set_cloexec(int fd) {
    if (fd >= 0) {
        int fl = fcntl(fd, F_GETFD);
        if (fl >= 0) fcntl(fd, F_SETFD, fl | FD_CLOEXEC);
    }
}

static uint32_t adb_checksum(const void *buf, uint32_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    uint32_t sum = 0;
    for (uint32_t i = 0; i < len; i++) sum += p[i];
    return sum;
}

static int write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    while (len > 0) {
        ssize_t n = write(fd, p, len);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (n == 0) return -1;
        p += n;
        len -= (size_t)n;
    }
    return 0;
}

static int read_all(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    while (len > 0) {
        ssize_t n = read(fd, p, len);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (n == 0) return -1;
        p += n;
        len -= (size_t)n;
    }
    return 0;
}

static int usb_send_msg(uint32_t cmd, uint32_t arg0, uint32_t arg1, const void *data, uint32_t len) {
    struct adb_msg m;
    m.command = cmd;
    m.arg0 = arg0;
    m.arg1 = arg1;
    m.data_length = len;
    m.data_check = len ? adb_checksum(data, len) : 0;
    m.magic = cmd ^ 0xffffffffu;

    pthread_mutex_lock(&g_tx_mu);
    int rc = 0;
    if (g_usb_fd < 0) {
        rc = -1;
    } else {
        if (write_all(g_usb_fd, &m, sizeof(m)) < 0) rc = -1;
        else if (len > 0 && write_all(g_usb_fd, data, len) < 0) rc = -1;
    }
    pthread_mutex_unlock(&g_tx_mu);
    return rc;
}

static int stream_send_wrte(stream_t *s, const void *data, uint32_t len) {
    const uint8_t *p = (const uint8_t *)data;
    while (len > 0) {
        uint32_t chunk = len > ADB_MAXDATA ? ADB_MAXDATA : len;
        pthread_mutex_lock(&s->mu);
        while (!s->ready_to_send && !s->closed) {
            pthread_cond_wait(&s->cv, &s->mu);
        }
        if (s->closed) {
            pthread_mutex_unlock(&s->mu);
            return -1;
        }
        s->ready_to_send = 0;
        pthread_mutex_unlock(&s->mu);

        if (usb_send_msg(A_WRTE, s->local_id, s->remote_id, p, chunk) < 0) return -1;
        p += chunk;
        len -= chunk;
    }
    return 0;
}

static stream_t *find_stream(uint32_t local_id) {
    for (int i = 0; i < MAX_STREAMS; i++) {
        if (g_streams[i].active && g_streams[i].local_id == local_id)
            return &g_streams[i];
    }
    return NULL;
}

static void close_stream_locked(stream_t *s) {
    if (!s->active) return;
    pthread_mutex_lock(&s->mu);
    s->closed = 1;
    pthread_cond_broadcast(&s->cv);
    int infd = s->in_fd;
    int outfd = s->out_fd;
    s->in_fd = -1;
    s->out_fd = -1;
    if (infd >= 0) {
        shutdown(infd, SHUT_RDWR);
        close(infd);
    }
    if (outfd >= 0 && outfd != infd) {
        shutdown(outfd, SHUT_RDWR);
        close(outfd);
    }
    if (s->pid > 0) { kill(s->pid, SIGHUP); }
    pthread_mutex_unlock(&s->mu);
}

static void *shell_thread(void *arg) {
    stream_t *s = (stream_t *)arg;
    uint8_t buf[16384];
    for (;;) {
        int fd = s->out_fd;
        if (fd < 0) break;
        ssize_t n = read(fd, buf, sizeof(buf));
        if (n <= 0) break;
        if (stream_send_wrte(s, buf, (uint32_t)n) < 0) break;
    }
    if (s->pid > 0) {
        int status = 0;
        waitpid(s->pid, &status, 0);
        s->pid = -1;
    }
    uint32_t lid = s->local_id, rid = s->remote_id;
    pthread_mutex_lock(&g_streams_mu);
    close_stream_locked(s);
    s->active = 0;
    pthread_mutex_unlock(&g_streams_mu);
    usb_send_msg(A_CLSE, lid, rid, NULL, 0);
    return NULL;
}

static void sync_send_fail(stream_t *s, const char *msg) {
    uint32_t len = (uint32_t)strlen(msg);
    uint8_t hdr[8];
    uint32_t id = ID_FAIL;
    memcpy(hdr, &id, 4);
    memcpy(hdr + 4, &len, 4);
    stream_send_wrte(s, hdr, 8);
    if (len) stream_send_wrte(s, msg, len);
}

static void *sync_thread(void *arg) {
    stream_t *s = (stream_t *)arg;
    int rfd = s->out_fd;
    uint8_t *buf = (uint8_t *)malloc(65536);
    if (!buf) goto done;

    for (;;) {
        uint32_t req[2];
        if (read_all(rfd, req, 8) < 0) break;
        uint32_t id = req[0];
        uint32_t len = req[1];
        if (id == ID_QUIT) break;
        if (len > 4096) { sync_send_fail(s, "path too long"); break; }

        char path[4097];
        if (len > 0 && read_all(rfd, path, len) < 0) break;
        path[len] = '\0';

        if (id == ID_STAT) {
            struct stat st;
            uint32_t resp[4] = { ID_STAT, 0, 0, 0 };
            if (lstat(path, &st) == 0) {
                resp[1] = (uint32_t)st.st_mode;
                resp[2] = (uint32_t)st.st_size;
                resp[3] = (uint32_t)st.st_mtime;
            }
            if (stream_send_wrte(s, resp, sizeof(resp)) < 0) break;
        } else if (id == ID_LIST) {
            DIR *d = opendir(path);
            if (d) {
                struct dirent *de;
                while ((de = readdir(d)) != NULL) {
                    char full[4096];
                    snprintf(full, sizeof(full), "%s/%s", path, de->d_name);
                    struct stat st;
                    memset(&st, 0, sizeof(st));
                    lstat(full, &st);
                    uint32_t nlen = (uint32_t)strlen(de->d_name);
                    uint32_t dent[5] = {
                        ID_DENT, (uint32_t)st.st_mode, (uint32_t)st.st_size,
                        (uint32_t)st.st_mtime, nlen
                    };
                    if (stream_send_wrte(s, dent, sizeof(dent)) < 0) break;
                    if (stream_send_wrte(s, de->d_name, nlen) < 0) break;
                }
                closedir(d);
            }
            uint32_t done_pkt[5] = { ID_DONE, 0, 0, 0, 0 };
            if (stream_send_wrte(s, done_pkt, sizeof(done_pkt)) < 0) break;
        } else if (id == ID_SEND) {
            mode_t mode = 0644;
            char *comma = strrchr(path, ',');
            if (comma) {
                *comma = '\0';
                mode = (mode_t)strtoul(comma + 1, NULL, 10);
            }
            int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, mode & 0777);
            int err = (fd < 0) ? errno : 0;
            uint32_t mtime = 0;
            for (;;) {
                uint32_t chdr[2];
                if (read_all(rfd, chdr, 8) < 0) { if (fd >= 0) close(fd); goto done; }
                if (chdr[0] == ID_DATA) {
                    uint32_t rem = chdr[1];
                    while (rem > 0) {
                        uint32_t n = rem > 65536 ? 65536 : rem;
                        if (read_all(rfd, buf, n) < 0) { if (fd >= 0) close(fd); goto done; }
                        if (fd >= 0 && !err) {
                            if (write_all(fd, buf, n) < 0) err = errno;
                        }
                        rem -= n;
                    }
                } else if (chdr[0] == ID_DONE) {
                    mtime = chdr[1];
                    break;
                } else {
                    if (fd >= 0) close(fd);
                    goto done;
                }
            }
            if (fd >= 0) {
                close(fd);
                chmod(path, mode & 0777);
                if (mtime) {
                    struct timeval tv[2] = { { (time_t)mtime, 0 }, { (time_t)mtime, 0 } };
                    utimes(path, tv);
                }
            }
            if (err) {
                sync_send_fail(s, strerror(err));
            } else {
                uint32_t ok[2] = { ID_OKAY, 0 };
                if (stream_send_wrte(s, ok, sizeof(ok)) < 0) break;
            }
        } else if (id == ID_RECV) {
            int fd = open(path, O_RDONLY | O_CLOEXEC);
            if (fd < 0) {
                sync_send_fail(s, strerror(errno));
                continue;
            }
            for (;;) {
                ssize_t n = read(fd, buf + 8, 8192);
                if (n < 0) {
                    close(fd);
                    sync_send_fail(s, strerror(errno));
                    goto next_req;
                }
                if (n == 0) break;
                uint32_t cid = ID_DATA, clen = (uint32_t)n;
                memcpy(buf, &cid, 4);
                memcpy(buf + 4, &clen, 4);
                if (stream_send_wrte(s, buf, (uint32_t)(8 + n)) < 0) {
                    close(fd);
                    goto done;
                }
            }
            close(fd);
            uint32_t done_pkt[2] = { ID_DONE, 0 };
            if (stream_send_wrte(s, done_pkt, sizeof(done_pkt)) < 0) break;
        } else {
            sync_send_fail(s, "unsupported sync cmd");
            break;
        }
    next_req:;
    }

done:
    free(buf);
    uint32_t lid = s->local_id, rid = s->remote_id;
    pthread_mutex_lock(&g_streams_mu);
    close_stream_locked(s);
    s->active = 0;
    pthread_mutex_unlock(&g_streams_mu);
    usb_send_msg(A_CLSE, lid, rid, NULL, 0);
    return NULL;
}

static void handle_open(uint32_t remote_id, const char *service) {
    if (strncmp(service, "reboot:", 7) == 0) {
        usb_send_msg(A_OKAY, 999, remote_id, NULL, 0);
        sync();
        if (fork() == 0) {
            usleep(100000);
            execl("/sbin/reboot", "reboot", "-q", (char *)NULL);
            _exit(0);
        }
        return;
    }

    pthread_mutex_lock(&g_streams_mu);
    stream_t *s = NULL;
    for (int i = 0; i < MAX_STREAMS; i++) {
        if (!g_streams[i].active) { s = &g_streams[i]; break; }
    }
    if (!s) {
        pthread_mutex_unlock(&g_streams_mu);
        usb_send_msg(A_CLSE, 0, remote_id, NULL, 0);
        return;
    }
    memset(s, 0, sizeof(*s));
    s->active = 1;
    s->local_id = g_next_id++;
    if (g_next_id == 0) g_next_id = 1;
    s->remote_id = remote_id;
    s->in_fd = -1;
    s->out_fd = -1;
    s->pid = -1;
    s->ready_to_send = 1;
    pthread_mutex_init(&s->mu, NULL);
    pthread_cond_init(&s->cv, NULL);
    uint32_t lid = s->local_id;
    pthread_mutex_unlock(&g_streams_mu);

    if (strncmp(service, "shell:", 6) == 0) {
        const char *cmd = service + 6;
        if (*cmd == '\0') {
            int master = -1, slave = -1;
            if (openpty(&master, &slave, NULL, NULL, NULL) < 0) goto fail;
            set_cloexec(master);
            set_cloexec(slave);
            pid_t pid = fork();
            if (pid < 0) { close(master); close(slave); goto fail; }
            if (pid == 0) {
                setsid();
                ioctl(slave, TIOCSCTTY, 0);
                dup2(slave, 0); dup2(slave, 1); dup2(slave, 2);
                for (int xfd = 3; xfd < 256; xfd++) close(xfd);
                setenv("PATH", "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin", 1);
                setenv("HOME", "/var/root", 1);
                setenv("TERM", "xterm-256color", 1);
                attach_system_bootstrap_if_available();
                execl("/bin/sh", "sh", "-i", (char *)NULL);
                _exit(127);
            }
            close(slave);
            s->in_fd = master;
            s->out_fd = master;
            s->pid = pid;
        } else {
            int p_in[2], p_out[2];
            if (pipe(p_in) < 0) goto fail;
            if (pipe(p_out) < 0) { close(p_in[0]); close(p_in[1]); goto fail; }
            set_cloexec(p_in[0]); set_cloexec(p_in[1]);
            set_cloexec(p_out[0]); set_cloexec(p_out[1]);
            pid_t pid = fork();
            if (pid < 0) {
                close(p_in[0]); close(p_in[1]); close(p_out[0]); close(p_out[1]);
                goto fail;
            }
            if (pid == 0) {
                dup2(p_in[0], 0);
                dup2(p_out[1], 1);
                dup2(p_out[1], 2);
                for (int xfd = 3; xfd < 256; xfd++) close(xfd);
                setenv("PATH", "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin", 1);
                setenv("HOME", "/var/root", 1);
                attach_system_bootstrap_if_available();
                execl("/bin/sh", "sh", "-c", cmd, (char *)NULL);
                _exit(127);
            }
            close(p_in[0]);
            close(p_out[1]);
            s->in_fd = p_in[1];
            s->out_fd = p_out[0];
            s->pid = pid;
        }
        usb_send_msg(A_OKAY, lid, remote_id, NULL, 0);
        pthread_t th;
        if (pthread_create(&th, NULL, shell_thread, s) == 0) {
            pthread_detach(th);
            return;
        }
        goto fail;
    } else if (strncmp(service, "sync:", 5) == 0) {
        int p[2];
        if (pipe(p) < 0) goto fail;
        set_cloexec(p[0]);
        set_cloexec(p[1]);
        s->out_fd = p[0];
        s->in_fd = p[1];
        usb_send_msg(A_OKAY, lid, remote_id, NULL, 0);
        pthread_t th;
        if (pthread_create(&th, NULL, sync_thread, s) == 0) {
            pthread_detach(th);
            return;
        }
        goto fail;
    } else if (strncmp(service, "tcp:", 4) == 0) {
        int port = atoi(service + 4);
        if (port <= 0 || port > 65535) goto fail;
        int sock = socket(AF_INET, SOCK_STREAM, 0);
        if (sock < 0) goto fail;
        set_cloexec(sock);
        int one = 1;
        setsockopt(sock, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
        struct sockaddr_in sin;
        memset(&sin, 0, sizeof(sin));
        sin.sin_len = sizeof(sin);
        sin.sin_family = AF_INET;
        sin.sin_port = htons((uint16_t)port);
        sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        if (connect(sock, (struct sockaddr *)&sin, sizeof(sin)) < 0) {
            close(sock);
            goto fail;
        }
        s->in_fd = sock;
        s->out_fd = sock;
        s->pid = -1;
        usb_send_msg(A_OKAY, lid, remote_id, NULL, 0);
        pthread_t th;
        if (pthread_create(&th, NULL, shell_thread, s) == 0) {
            pthread_detach(th);
            return;
        }
        goto fail;
    }

fail:
    pthread_mutex_lock(&g_streams_mu);
    close_stream_locked(s);
    s->active = 0;
    pthread_mutex_unlock(&g_streams_mu);
    usb_send_msg(A_CLSE, 0, remote_id, NULL, 0);
}

int main(void) {
    signal(SIGPIPE, SIG_IGN);
    signal(SIGCHLD, SIG_IGN);

    uint8_t *payload = (uint8_t *)malloc(ADB_MAXDATA + 16);
    if (!payload) return 1;

    for (;;) {
        int fd = open("/dev/firefly_adb", O_RDWR | O_CLOEXEC);
        if (fd < 0) {
            usleep(500000);
            continue;
        }
        pthread_mutex_lock(&g_tx_mu);
        g_usb_fd = fd;
        pthread_mutex_unlock(&g_tx_mu);

        for (;;) {
            struct adb_msg m;
            if (read_all(fd, &m, sizeof(m)) < 0) break;
            if ((m.command ^ 0xffffffffu) != m.magic) continue;
            if (m.data_length > ADB_MAXDATA) break;
            if (m.data_length > 0 && read_all(fd, payload, m.data_length) < 0) break;
            payload[m.data_length] = '\0';

            if (m.command == A_CNXN) {
                static const char kBanner[] =
                    "device::ro.product.name=firefly-sequoia;ro.product.model=ROC-RK3588S-PC;ro.product.device=rk3588s;";
                usb_send_msg(A_CNXN, ADB_VERSION, ADB_MAXDATA, kBanner, (uint32_t)sizeof(kBanner));
            } else if (m.command == A_OPEN) {
                handle_open(m.arg0, (const char *)payload);
            } else if (m.command == A_OKAY) {
                pthread_mutex_lock(&g_streams_mu);
                stream_t *s = find_stream(m.arg1);
                if (s) {
                    pthread_mutex_lock(&s->mu);
                    s->ready_to_send = 1;
                    pthread_cond_signal(&s->cv);
                    pthread_mutex_unlock(&s->mu);
                }
                pthread_mutex_unlock(&g_streams_mu);
            } else if (m.command == A_WRTE) {
                int wfd = -1;
                uint32_t lid = 0, rid = 0;
                pthread_mutex_lock(&g_streams_mu);
                stream_t *s = find_stream(m.arg1);
                if (s && !s->closed && s->in_fd >= 0) {
                    wfd = s->in_fd;
                    lid = s->local_id;
                    rid = s->remote_id;
                }
                pthread_mutex_unlock(&g_streams_mu);
                if (wfd >= 0) {
                    if (m.data_length > 0) write_all(wfd, payload, m.data_length);
                    usb_send_msg(A_OKAY, lid, rid, NULL, 0);
                }
            } else if (m.command == A_CLSE) {
                pthread_mutex_lock(&g_streams_mu);
                stream_t *s = find_stream(m.arg1);
                if (s) close_stream_locked(s);
                pthread_mutex_unlock(&g_streams_mu);
            }
        }

        pthread_mutex_lock(&g_tx_mu);
        g_usb_fd = -1;
        pthread_mutex_unlock(&g_tx_mu);
        close(fd);

        pthread_mutex_lock(&g_streams_mu);
        for (int i = 0; i < MAX_STREAMS; i++) close_stream_locked(&g_streams[i]);
        pthread_mutex_unlock(&g_streams_mu);
        usleep(200000);
    }
    return 0;
}
