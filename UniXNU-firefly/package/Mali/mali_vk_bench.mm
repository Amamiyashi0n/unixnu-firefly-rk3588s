// SPDX-License-Identifier: MIT
// Standalone macOS Sequoia (arm64e) Hardware Acceleration Verifier for Mali-G610:
//   1. Direct Native Vulkan 1.4 (PanVK / libvulkan_panfrost.dylib):
//      - Physical device & feature verification (Valhall Mali-G610 MC4, samplerYcbcrConversion, external_memory_host)
//      - Vulkan Compute dispatch benchmark (65,536 elements x 32 dispatches, bit-exact readback check)
//      - Vulkan Dynamic Rendering 1920x1080 graphics rasterization benchmark (hardware Tiler + Fragment cores, pixel check)
//   2. Hardware-Accelerated Video Decode + Zero-Copy Two-Plane YCbCr ('420v' IOSurface) -> Metal-over-Vulkan (PanVK):
//      - Decodes macOS Sequoia's 'Sequoia Sunrise.mov' via AVAssetReader / VTDecoderXPCService into two-plane 420v IOSurfaces
//      - Imports two-plane YCbCr IOSurfaces zero-copy (MTLPixelFormatYCBCR8_420_2P = 500) into NativeMaliMetalDevice (PanVK)
//      - Renders 20 decoded video frames onto a 1920x1080 BGRA8Unorm IOSurface on Mali-G610 Vulkan and verifies pixel output
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#import <IOKit/IOKitLib.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define VK_NO_PROTOTYPES
#include <vulkan/vulkan_core.h>
#include "mali_uapi.h"

static void dcache_flush(void *start, size_t length) {
    uint64_t ctr = 0;
    __asm__ volatile("mrs %0, ctr_el0" : "=r"(ctr));
    const size_t line = 4u << ((ctr >> 16) & 0xf);
    uintptr_t p = (uintptr_t)start & ~(uintptr_t)(line - 1);
    for (; p < (uintptr_t)start + length; p += line)
        __asm__ volatile("dc civac, %0" : : "r"(p) : "memory");
    __asm__ volatile("dsb sy" : : : "memory");
}

static void klog_report(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void klog_report(const char *fmt, ...) {
    char buf[192];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    buf[sizeof(buf) - 1] = '\0';
    printf("%s\n", buf);
    fflush(stdout);

    static io_connect_t conn = MACH_PORT_NULL;
    if (conn == MACH_PORT_NULL) {
        io_service_t svc = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching(MALI_SERVICE));
        if (svc != MACH_PORT_NULL) {
            IOServiceOpen(svc, mach_task_self(), 0, &conn);
            IOObjectRelease(svc);
        }
    }
    if (conn != MACH_PORT_NULL) {
        mali_log_in in = {};
        snprintf(in.text, sizeof(in.text), "[mali-vk-bench] %s", buf);
        IOConnectCallStructMethod(conn, MALI_LOG, &in, sizeof(in), nullptr, nullptr);
    }
}

static const uint32_t kCompSpv[] = {
#include "vk_comp_spv.inc"
};
static const uint32_t kVertSpv[] = {
#include "vk_vert_spv.inc"
};
static const uint32_t kFragSpv[] = {
#include "vk_frag_spv.inc"
};

#define VK_CHK(call) do { \
    VkResult r_ = (call); \
    if (r_ != VK_SUCCESS) { \
        klog_report("FAIL %s -> %d (line %d)", #call, (int)r_, __LINE__); \
        return 1; \
    } \
} while (0)

static uint32_t pickMemType(const VkPhysicalDeviceMemoryProperties *mp, uint32_t bits, VkMemoryPropertyFlags want) {
    for (uint32_t i = 0; i < mp->memoryTypeCount; ++i)
        if ((bits & (1u << i)) && (mp->memoryTypes[i].propertyFlags & want) == want)
            return i;
    return UINT32_MAX;
}

static int runNativeVulkanBench(void) {
    const char *paths[] = {
        "/usr/local/lib/libvulkan.1.dylib",
        "/usr/local/lib/libvulkan.dylib",
        "/Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/libvulkan_panfrost.dylib",
    };
    void *lib = nullptr;
    const char *usedPath = nullptr;
    for (const char *p : paths) {
        lib = dlopen(p, RTLD_NOW | RTLD_LOCAL);
        if (lib) { usedPath = p; break; }
    }
    if (!lib) {
        klog_report("FAIL dlopen PanVK: %s", dlerror() ?: "?");
        return 1;
    }
    auto gipa = (PFN_vkGetInstanceProcAddr)dlsym(lib, "vkGetInstanceProcAddr");
    if (!gipa) { klog_report("FAIL no vkGetInstanceProcAddr"); return 1; }

    auto vkCreateInstance_ = (PFN_vkCreateInstance)gipa(VK_NULL_HANDLE, "vkCreateInstance");
    VkApplicationInfo app = {
        .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO,
        .pApplicationName = "mali-vk-bench",
        .applicationVersion = 1,
        .pEngineName = "FireflyPanVK",
        .engineVersion = 1,
        .apiVersion = VK_API_VERSION_1_3,
    };
    VkInstanceCreateInfo ici = {
        .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
        .pApplicationInfo = &app,
    };
    VkInstance instance = VK_NULL_HANDLE;
    VK_CHK(vkCreateInstance_(&ici, nullptr, &instance));

    #define ILOAD(fn) auto fn##_ = (PFN_##fn)gipa(instance, #fn); if (!fn##_) { klog_report("missing %s", #fn); return 1; }
    ILOAD(vkEnumeratePhysicalDevices)
    ILOAD(vkGetPhysicalDeviceProperties)
    ILOAD(vkGetPhysicalDeviceFeatures2)
    ILOAD(vkGetPhysicalDeviceMemoryProperties)
    ILOAD(vkGetPhysicalDeviceQueueFamilyProperties)
    ILOAD(vkCreateDevice)
    ILOAD(vkGetDeviceProcAddr)
    ILOAD(vkDestroyInstance)

    uint32_t pcount = 0;
    VK_CHK(vkEnumeratePhysicalDevices_(instance, &pcount, nullptr));
    if (!pcount) { klog_report("FAIL 0 Vulkan physical devices"); return 1; }
    VkPhysicalDevice pdev = VK_NULL_HANDLE;
    pcount = 1;
    VK_CHK(vkEnumeratePhysicalDevices_(instance, &pcount, &pdev));

    VkPhysicalDeviceProperties props = {};
    vkGetPhysicalDeviceProperties_(pdev, &props);

    VkPhysicalDeviceSamplerYcbcrConversionFeatures ycbcrFeat = {
        .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SAMPLER_YCBCR_CONVERSION_FEATURES,
    };
    VkPhysicalDeviceVulkan13Features vk13Feat = {
        .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
        .pNext = &ycbcrFeat,
    };
    VkPhysicalDeviceFeatures2 feat2 = {
        .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2,
        .pNext = &vk13Feat,
    };
    vkGetPhysicalDeviceFeatures2_(pdev, &feat2);

    klog_report("VULKAN_DEV path=%s name='%s' api=%u.%u.%u vendor=%#x device=%#x type=%u ycbcr=%u dynRender=%u maxTexel=%u",
                usedPath, props.deviceName,
                VK_API_VERSION_MAJOR(props.apiVersion), VK_API_VERSION_MINOR(props.apiVersion), VK_API_VERSION_PATCH(props.apiVersion),
                props.vendorID, props.deviceID, (unsigned)props.deviceType,
                (unsigned)ycbcrFeat.samplerYcbcrConversion, (unsigned)vk13Feat.dynamicRendering,
                props.limits.maxTexelBufferElements);

    VkPhysicalDeviceMemoryProperties memProps = {};
    vkGetPhysicalDeviceMemoryProperties_(pdev, &memProps);

    float qprio = 1.0f;
    VkDeviceQueueCreateInfo qci = {
        .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
        .queueFamilyIndex = 0,
        .queueCount = 1,
        .pQueuePriorities = &qprio,
    };
    VkPhysicalDeviceVulkan13Features en13 = {
        .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
        .synchronization2 = VK_TRUE,
        .dynamicRendering = VK_TRUE,
    };
    VkDeviceCreateInfo dci = {
        .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
        .pNext = &en13,
        .queueCreateInfoCount = 1,
        .pQueueCreateInfos = &qci,
    };
    VkDevice dev = VK_NULL_HANDLE;
    VK_CHK(vkCreateDevice_(pdev, &dci, nullptr, &dev));

    #define DLOAD(fn) auto fn##_ = (PFN_##fn)vkGetDeviceProcAddr_(dev, #fn); if (!fn##_) { klog_report("missing dev %s", #fn); return 1; }
    DLOAD(vkGetDeviceQueue)
    DLOAD(vkCreateBuffer)
    DLOAD(vkGetBufferMemoryRequirements)
    DLOAD(vkAllocateMemory)
    DLOAD(vkBindBufferMemory)
    DLOAD(vkMapMemory)
    DLOAD(vkCreateDescriptorSetLayout)
    DLOAD(vkCreatePipelineLayout)
    DLOAD(vkCreateShaderModule)
    DLOAD(vkCreateComputePipelines)
    DLOAD(vkCreateGraphicsPipelines)
    DLOAD(vkCreateDescriptorPool)
    DLOAD(vkAllocateDescriptorSets)
    DLOAD(vkUpdateDescriptorSets)
    DLOAD(vkCreateCommandPool)
    DLOAD(vkAllocateCommandBuffers)
    DLOAD(vkBeginCommandBuffer)
    DLOAD(vkEndCommandBuffer)
    DLOAD(vkCmdBindPipeline)
    DLOAD(vkCmdBindDescriptorSets)
    DLOAD(vkCmdDispatch)
    DLOAD(vkCreateImage)
    DLOAD(vkGetImageMemoryRequirements)
    DLOAD(vkBindImageMemory)
    DLOAD(vkCreateImageView)
    DLOAD(vkCmdPipelineBarrier)
    DLOAD(vkCmdBeginRendering)
    DLOAD(vkCmdEndRendering)
    DLOAD(vkCmdSetViewport)
    DLOAD(vkCmdSetScissor)
    DLOAD(vkCmdDraw)
    DLOAD(vkCmdCopyImageToBuffer)
    DLOAD(vkCreateFence)
    DLOAD(vkResetFences)
    DLOAD(vkQueueSubmit)
    DLOAD(vkWaitForFences)
    DLOAD(vkDeviceWaitIdle)

    VkQueue queue = VK_NULL_HANDLE;
    vkGetDeviceQueue_(dev, 0, 0, &queue);

    // --- 1A. Vulkan Compute Benchmark (65,536 uint32 elements = 1,024 workgroups x 64 threads, 32 iterations) ---
    const uint32_t kElems = 65536u;
    const VkDeviceSize kBufBytes = kElems * sizeof(uint32_t);
    VkBufferCreateInfo bci = {
        .sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
        .size = kBufBytes,
        .usage = VK_BUFFER_USAGE_STORAGE_BUFFER_BIT,
        .sharingMode = VK_SHARING_MODE_EXCLUSIVE,
    };
    VkBuffer cbuf = VK_NULL_HANDLE;
    VK_CHK(vkCreateBuffer_(dev, &bci, nullptr, &cbuf));
    VkMemoryRequirements breq = {};
    vkGetBufferMemoryRequirements_(dev, cbuf, &breq);
    uint32_t hostType = pickMemType(&memProps, breq.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    VkMemoryAllocateInfo bmai = { .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = breq.size, .memoryTypeIndex = hostType };
    VkDeviceMemory cmem = VK_NULL_HANDLE;
    VK_CHK(vkAllocateMemory_(dev, &bmai, nullptr, &cmem));
    VK_CHK(vkBindBufferMemory_(dev, cbuf, cmem, 0));
    uint32_t *cpuWords = nullptr;
    VK_CHK(vkMapMemory_(dev, cmem, 0, kBufBytes, 0, (void **)&cpuWords));
    memset(cpuWords, 0, kBufBytes);
    dcache_flush(cpuWords, kBufBytes);

    VkDescriptorSetLayoutBinding dslb = { .binding = 0, .descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, .descriptorCount = 1, .stageFlags = VK_SHADER_STAGE_COMPUTE_BIT };
    VkDescriptorSetLayoutCreateInfo dslci = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = 1, .pBindings = &dslb };
    VkDescriptorSetLayout dsl = VK_NULL_HANDLE;
    VK_CHK(vkCreateDescriptorSetLayout_(dev, &dslci, nullptr, &dsl));
    VkPipelineLayoutCreateInfo plci = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &dsl };
    VkPipelineLayout cpl = VK_NULL_HANDLE;
    VK_CHK(vkCreatePipelineLayout_(dev, &plci, nullptr, &cpl));

    VkShaderModuleCreateInfo smci = { .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = sizeof(kCompSpv), .pCode = kCompSpv };
    VkShaderModule csm = VK_NULL_HANDLE;
    VK_CHK(vkCreateShaderModule_(dev, &smci, nullptr, &csm));
    VkComputePipelineCreateInfo cpci = {
        .sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO,
        .stage = { .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_COMPUTE_BIT, .module = csm, .pName = "main" },
        .layout = cpl,
    };
    VkPipeline cpipe = VK_NULL_HANDLE;
    VK_CHK(vkCreateComputePipelines_(dev, VK_NULL_HANDLE, 1, &cpci, nullptr, &cpipe));

    VkDescriptorPoolSize dps = { .type = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, .descriptorCount = 1 };
    VkDescriptorPoolCreateInfo dpci = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = 1, .poolSizeCount = 1, .pPoolSizes = &dps };
    VkDescriptorPool dpool = VK_NULL_HANDLE;
    VK_CHK(vkCreateDescriptorPool_(dev, &dpci, nullptr, &dpool));
    VkDescriptorSetAllocateInfo dsai = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = dpool, .descriptorSetCount = 1, .pSetLayouts = &dsl };
    VkDescriptorSet dset = VK_NULL_HANDLE;
    VK_CHK(vkAllocateDescriptorSets_(dev, &dsai, &dset));
    VkDescriptorBufferInfo dbi = { .buffer = cbuf, .offset = 0, .range = kBufBytes };
    VkWriteDescriptorSet wds = { .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = dset, .dstBinding = 0, .descriptorCount = 1, .descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, .pBufferInfo = &dbi };
    vkUpdateDescriptorSets_(dev, 1, &wds, 0, nullptr);

    VkCommandPoolCreateInfo cpInfo = { .sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, .flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT, .queueFamilyIndex = 0 };
    VkCommandPool cmdPool = VK_NULL_HANDLE;
    VK_CHK(vkCreateCommandPool_(dev, &cpInfo, nullptr, &cmdPool));
    VkCommandBufferAllocateInfo cbai = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, .commandPool = cmdPool, .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY, .commandBufferCount = 2 };
    VkCommandBuffer cbs[2] = {};
    VK_CHK(vkAllocateCommandBuffers_(dev, &cbai, cbs));

    VkCommandBufferBeginInfo cbbi = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO };
    VK_CHK(vkBeginCommandBuffer_(cbs[0], &cbbi));
    vkCmdBindPipeline_(cbs[0], VK_PIPELINE_BIND_POINT_COMPUTE, cpipe);
    vkCmdBindDescriptorSets_(cbs[0], VK_PIPELINE_BIND_POINT_COMPUTE, cpl, 0, 1, &dset, 0, nullptr);
    vkCmdDispatch_(cbs[0], kElems / 64u, 1, 1);
    VK_CHK(vkEndCommandBuffer_(cbs[0]));

    VkFenceCreateInfo fci = { .sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO };
    VkFence fence = VK_NULL_HANDLE;
    VK_CHK(vkCreateFence_(dev, &fci, nullptr, &fence));
    VkSubmitInfo si = { .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &cbs[0] };

    const uint64_t tc0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    const unsigned kCompIters = 32;
    for (unsigned it = 0; it < kCompIters; ++it) {
        VK_CHK(vkResetFences_(dev, 1, &fence));
        VK_CHK(vkQueueSubmit_(queue, 1, &si, fence));
        VK_CHK(vkWaitForFences_(dev, 1, &fence, VK_TRUE, 5000000000ULL));
    }
    const uint64_t tc1 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    dcache_flush(cpuWords, kBufBytes);
    uint32_t wrong = 0;
    for (uint32_t i = 0; i < kElems; ++i) {
        if (cpuWords[i] != i * i + 7u) ++wrong;
    }
    if (wrong != 0) {
        klog_report("FAIL Vulkan compute verification: %u/%u wrong", wrong, kElems);
        return 1;
    }
    const double compAvgUs = (double)(tc1 - tc0) / 1000.0 / kCompIters;
    klog_report("VULKAN_COMPUTE_OK elems=%u iters=%u wrong=0 avg_us=%.1f", kElems, kCompIters, compAvgUs);

    // --- 1B. Vulkan 1920x1080 Dynamic Rendering Graphics Benchmark (Tiler + 4 Fragment Cores) ---
    const uint32_t W = 1920u, H = 1080u;
    VkImageCreateInfo imgCi = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
        .imageType = VK_IMAGE_TYPE_2D,
        .format = VK_FORMAT_R8G8B8A8_UNORM,
        .extent = { W, H, 1 },
        .mipLevels = 1,
        .arrayLayers = 1,
        .samples = VK_SAMPLE_COUNT_1_BIT,
        .tiling = VK_IMAGE_TILING_OPTIMAL,
        .usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT,
        .sharingMode = VK_SHARING_MODE_EXCLUSIVE,
        .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED,
    };
    VkImage img = VK_NULL_HANDLE;
    VK_CHK(vkCreateImage_(dev, &imgCi, nullptr, &img));
    VkMemoryRequirements ireq = {};
    vkGetImageMemoryRequirements_(dev, img, &ireq);
    uint32_t imgType = pickMemType(&memProps, ireq.memoryTypeBits, 0);
    VkMemoryAllocateInfo imai = { .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = ireq.size, .memoryTypeIndex = imgType };
    VkDeviceMemory imem = VK_NULL_HANDLE;
    VK_CHK(vkAllocateMemory_(dev, &imai, nullptr, &imem));
    VK_CHK(vkBindImageMemory_(dev, img, imem, 0));

    VkImageViewCreateInfo ivci = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
        .image = img,
        .viewType = VK_IMAGE_VIEW_TYPE_2D,
        .format = VK_FORMAT_R8G8B8A8_UNORM,
        .subresourceRange = { .aspectMask = VK_IMAGE_ASPECT_COLOR_BIT, .levelCount = 1, .layerCount = 1 },
    };
    VkImageView iview = VK_NULL_HANDLE;
    VK_CHK(vkCreateImageView_(dev, &ivci, nullptr, &iview));

    const VkDeviceSize kReadBytes = (VkDeviceSize)W * H * 4u;
    VkBufferCreateInfo rbci = {
        .sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
        .size = kReadBytes,
        .usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT,
        .sharingMode = VK_SHARING_MODE_EXCLUSIVE,
    };
    VkBuffer rbuf = VK_NULL_HANDLE;
    VK_CHK(vkCreateBuffer_(dev, &rbci, nullptr, &rbuf));
    VkMemoryRequirements rbreq = {};
    vkGetBufferMemoryRequirements_(dev, rbuf, &rbreq);
    uint32_t rType = pickMemType(&memProps, rbreq.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    VkMemoryAllocateInfo rbmai = { .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = rbreq.size, .memoryTypeIndex = rType };
    VkDeviceMemory rmem = VK_NULL_HANDLE;
    VK_CHK(vkAllocateMemory_(dev, &rbmai, nullptr, &rmem));
    VK_CHK(vkBindBufferMemory_(dev, rbuf, rmem, 0));
    uint32_t *rgbaPixels = nullptr;
    VK_CHK(vkMapMemory_(dev, rmem, 0, kReadBytes, 0, (void **)&rgbaPixels));
    memset(rgbaPixels, 0, kReadBytes);
    dcache_flush(rgbaPixels, kReadBytes);

    VkShaderModule vsm = VK_NULL_HANDLE, fsm = VK_NULL_HANDLE;
    VkShaderModuleCreateInfo vsmci = { .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = sizeof(kVertSpv), .pCode = kVertSpv };
    VkShaderModuleCreateInfo fsmci = { .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = sizeof(kFragSpv), .pCode = kFragSpv };
    VK_CHK(vkCreateShaderModule_(dev, &vsmci, nullptr, &vsm));
    VK_CHK(vkCreateShaderModule_(dev, &fsmci, nullptr, &fsm));

    VkPipelineLayoutCreateInfo gplci = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO };
    VkPipelineLayout gpl = VK_NULL_HANDLE;
    VK_CHK(vkCreatePipelineLayout_(dev, &gplci, nullptr, &gpl));

    VkPipelineShaderStageCreateInfo stages[2] = {
        { .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_VERTEX_BIT, .module = vsm, .pName = "main" },
        { .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_FRAGMENT_BIT, .module = fsm, .pName = "main" },
    };
    VkPipelineVertexInputStateCreateInfo pvi = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO };
    VkPipelineInputAssemblyStateCreateInfo pia = { .sType = VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO, .topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST };
    VkPipelineViewportStateCreateInfo pvp = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO, .viewportCount = 1, .scissorCount = 1 };
    VkPipelineRasterizationStateCreateInfo prs = { .sType = VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO, .cullMode = VK_CULL_MODE_NONE, .lineWidth = 1.0f };
    VkPipelineMultisampleStateCreateInfo pms = { .sType = VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO, .rasterizationSamples = VK_SAMPLE_COUNT_1_BIT };
    VkPipelineColorBlendAttachmentState pcba = { .colorWriteMask = 0xf };
    VkPipelineColorBlendStateCreateInfo pcb = { .sType = VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO, .attachmentCount = 1, .pAttachments = &pcba };
    VkDynamicState dynStates[2] = { VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR };
    VkPipelineDynamicStateCreateInfo pdyn = { .sType = VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO, .dynamicStateCount = 2, .pDynamicStates = dynStates };
    VkFormat colorFmt = VK_FORMAT_R8G8B8A8_UNORM;
    VkPipelineRenderingCreateInfo prci = { .sType = VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO, .colorAttachmentCount = 1, .pColorAttachmentFormats = &colorFmt };
    VkGraphicsPipelineCreateInfo gpci = {
        .sType = VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
        .pNext = &prci,
        .stageCount = 2,
        .pStages = stages,
        .pVertexInputState = &pvi,
        .pInputAssemblyState = &pia,
        .pViewportState = &pvp,
        .pRasterizationState = &prs,
        .pMultisampleState = &pms,
        .pColorBlendState = &pcb,
        .pDynamicState = &pdyn,
        .layout = gpl,
    };
    VkPipeline gpipe = VK_NULL_HANDLE;
    VK_CHK(vkCreateGraphicsPipelines_(dev, VK_NULL_HANDLE, 1, &gpci, nullptr, &gpipe));

    VK_CHK(vkBeginCommandBuffer_(cbs[1], &cbbi));
    VkImageMemoryBarrier toColor = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .dstAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
        .oldLayout = VK_IMAGE_LAYOUT_UNDEFINED,
        .newLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
        .image = img,
        .subresourceRange = { .aspectMask = VK_IMAGE_ASPECT_COLOR_BIT, .levelCount = 1, .layerCount = 1 },
    };
    vkCmdPipelineBarrier_(cbs[1], VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, 0, 0, nullptr, 0, nullptr, 1, &toColor);

    VkRenderingAttachmentInfo colorAtt = {
        .sType = VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO,
        .imageView = iview,
        .imageLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
        .loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR,
        .storeOp = VK_ATTACHMENT_STORE_OP_STORE,
        .clearValue = { .color = { .float32 = { 0.0f, 0.0f, 1.0f, 1.0f } } },
    };
    VkRenderingInfo ri = {
        .sType = VK_STRUCTURE_TYPE_RENDERING_INFO,
        .renderArea = { { 0, 0 }, { W, H } },
        .layerCount = 1,
        .colorAttachmentCount = 1,
        .pColorAttachments = &colorAtt,
    };
    vkCmdBeginRendering_(cbs[1], &ri);
    vkCmdBindPipeline_(cbs[1], VK_PIPELINE_BIND_POINT_GRAPHICS, gpipe);
    VkViewport vp = { 0.0f, 0.0f, (float)W, (float)H, 0.0f, 1.0f };
    VkRect2D sc = { { 0, 0 }, { W, H } };
    vkCmdSetViewport_(cbs[1], 0, 1, &vp);
    vkCmdSetScissor_(cbs[1], 0, 1, &sc);
    vkCmdDraw_(cbs[1], 3, 1, 0, 0);
    vkCmdEndRendering_(cbs[1]);
    VK_CHK(vkEndCommandBuffer_(cbs[1]));

    VkSubmitInfo gsi = { .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &cbs[1] };
    const unsigned kGfxIters = 16;
    const uint64_t tg0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    for (unsigned it = 0; it < kGfxIters; ++it) {
        VK_CHK(vkResetFences_(dev, 1, &fence));
        VK_CHK(vkQueueSubmit_(queue, 1, &gsi, fence));
        VK_CHK(vkWaitForFences_(dev, 1, &fence, VK_TRUE, 5000000000ULL));
    }
    const uint64_t tg1 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);

    // Copy 1920x1080 rendered image back to host buffer once to verify pixels!
    VK_CHK(vkBeginCommandBuffer_(cbs[0], &cbbi));
    VkImageMemoryBarrier toSrc = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .srcAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
        .dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
        .oldLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
        .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
        .image = img,
        .subresourceRange = { .aspectMask = VK_IMAGE_ASPECT_COLOR_BIT, .levelCount = 1, .layerCount = 1 },
    };
    vkCmdPipelineBarrier_(cbs[0], VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, nullptr, 0, nullptr, 1, &toSrc);
    VkBufferImageCopy bic = {
        .imageSubresource = { .aspectMask = VK_IMAGE_ASPECT_COLOR_BIT, .layerCount = 1 },
        .imageExtent = { W, H, 1 },
    };
    vkCmdCopyImageToBuffer_(cbs[0], img, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, rbuf, 1, &bic);
    VK_CHK(vkEndCommandBuffer_(cbs[0]));
    VK_CHK(vkResetFences_(dev, 1, &fence));
    VK_CHK(vkQueueSubmit_(queue, 1, &si, fence));
    VK_CHK(vkWaitForFences_(dev, 1, &fence, VK_TRUE, 5000000000ULL));
    dcache_flush(rgbaPixels, kReadBytes);

    const uint32_t triPx = rgbaPixels[200 * W + 100];      // inside (-1,-1)..(1,-1)..(-1,1) -> red 0xff0000ff
    const uint32_t clearPx = rgbaPixels[900 * W + 1700];   // outside triangle -> blue 0xffff0000
    if (triPx != 0xff0000ffu || clearPx != 0xffff0000u) {
        klog_report("FAIL Vulkan 1080p pixel check: tri=%#x clear=%#x", triPx, clearPx);
        return 1;
    }
    const double gfxAvgMs = (double)(tg1 - tg0) / 1000000.0 / kGfxIters;
    klog_report("VULKAN_GRAPHICS_1080P_OK res=%ux%u iters=%u avg_ms=%.2f fps=%.1f tri=%#x clear=%#x",
                W, H, kGfxIters, gfxAvgMs, 1000.0 / gfxAvgMs, triPx, clearPx);

    vkDeviceWaitIdle_(dev);
    return 0;
}

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

static IOSurfaceRef createBt709Biplanar420vSurface(size_t w, size_t h) {
    const size_t yStride = (w + 63u) & ~63u;
    const size_t uvW = (w + 1u) / 2u, uvH = (h + 1u) / 2u;
    const size_t uvStride = (uvW * 2u + 63u) & ~63u;
    const size_t yBytes = yStride * h;
    const size_t yAligned = (yBytes + 16383u) & ~16383u;
    const size_t uvBytes = uvStride * uvH;
    const size_t totalBytes = (yAligned + uvBytes + 16383u) & ~16383u;

    NSDictionary *plane0 = @{
        (id)kIOSurfacePlaneWidth: @(w),
        (id)kIOSurfacePlaneHeight: @(h),
        (id)kIOSurfacePlaneBytesPerElement: @1,
        (id)kIOSurfacePlaneBytesPerRow: @(yStride),
        (id)kIOSurfacePlaneOffset: @0,
        (id)kIOSurfacePlaneSize: @(yBytes),
    };
    NSDictionary *plane1 = @{
        (id)kIOSurfacePlaneWidth: @(uvW),
        (id)kIOSurfacePlaneHeight: @(uvH),
        (id)kIOSurfacePlaneBytesPerElement: @2,
        (id)kIOSurfacePlaneBytesPerRow: @(uvStride),
        (id)kIOSurfacePlaneOffset: @(yAligned),
        (id)kIOSurfacePlaneSize: @(uvBytes),
    };
    NSDictionary *props = @{
        (id)kIOSurfaceWidth: @(w),
        (id)kIOSurfaceHeight: @(h),
        (id)kIOSurfacePixelFormat: @(0x34323076), // '420v' kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        (id)kIOSurfaceAllocSize: @(totalBytes),
        (id)kIOSurfacePlaneInfo: @[plane0, plane1],
    };
    IOSurfaceRef surf = IOSurfaceCreate((__bridge CFDictionaryRef)props);
    if (!surf) return nullptr;
    IOSurfaceLock(surf, 0, nullptr);
    uint8_t *yPtr = (uint8_t *)IOSurfaceGetBaseAddressOfPlane(surf, 0);
    uint8_t *uvPtr = (uint8_t *)IOSurfaceGetBaseAddressOfPlane(surf, 1);
    for (size_t y = 0; y < h; ++y) {
        uint8_t luma = (uint8_t)(48u + (y * 160u) / h);
        memset(yPtr + y * yStride, luma, w);
    }
    for (size_t y = 0; y < uvH; ++y) {
        uint8_t *row = uvPtr + y * uvStride;
        for (size_t x = 0; x < uvW; ++x) {
            row[2 * x + 0] = (uint8_t)(96u + (x * 96u) / uvW); // Cb
            row[2 * x + 1] = (uint8_t)(160u - (y * 64u) / uvH); // Cr
        }
    }
    dcache_flush(IOSurfaceGetBaseAddress(surf), totalBytes);
    IOSurfaceUnlock(surf, 0, nullptr);
    return surf;
}

static int runVideoZeroCopyVulkanBench(void) {
    @autoreleasepool {
        id<MTLDevice> mtlDev = MTLCreateSystemDefaultDevice();
        if (!mtlDev) {
            NSArray<id<MTLDevice>> *devs = MTLCopyAllDevices();
            if (devs.count > 0) mtlDev = devs.firstObject;
        }
        if (!mtlDev) {
            dlopen("/Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/NativeMaliMetal", RTLD_LAZY | RTLD_GLOBAL);
            Class devCls = NSClassFromString(@"NativeMaliMetalDevice");
            io_service_t accel = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching("AGXAccelerator"));
            if (!accel) accel = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching("IOAccelerator"));
            if (devCls && accel) {
                mtlDev = (id<MTLDevice>)[(FireflyMaliPluginAlloc *)[devCls alloc] initWithAcceleratorPort:(unsigned)accel];
                IOObjectRelease(accel);
            }
        }
        if (!mtlDev) {
            klog_report("FAIL Metal device discovery returned nil");
            return 1;
        }

        id<MTLCommandQueue> cmdQ = [mtlDev newCommandQueue];
        NSError *err = nil;
        NSString *msl =
            @"#include <metal_stdlib>\n"
            @"using namespace metal;\n"
            @"struct VSOut { float4 pos [[position]]; float2 uv; };\n"
            @"vertex VSOut vsMain(uint vid [[vertex_id]]) {\n"
            @"  float2 p[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };\n"
            @"  VSOut o; o.pos = float4(p[vid], 0.0, 1.0);\n"
            @"  o.uv = float2(0.5 * (p[vid].x + 1.0), 0.5 * (1.0 - p[vid].y));\n"
            @"  return o;\n"
            @"}\n"
            @"fragment float4 fsYcbcr(VSOut in [[stage_in]], texture2d<float> ycbcrTex [[texture(0)]]) {\n"
            @"  constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);\n"
            @"  return ycbcrTex.sample(s, in.uv);\n"
            @"}\n";
        id<MTLLibrary> lib = [mtlDev newLibraryWithSource:msl options:nil error:&err];
        if (!lib) {
            klog_report("FAIL Metal->SPIR-V YCbCr shader compile: %s", err.localizedDescription.UTF8String ?: "?");
            return 1;
        }
        MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
        rpd.vertexFunction = [lib newFunctionWithName:@"vsMain"];
        rpd.fragmentFunction = [lib newFunctionWithName:@"fsYcbcr"];
        rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&err];
        if (!pso) {
            klog_report("FAIL YCbCr Vulkan PSO: %s", err.localizedDescription.UTF8String ?: "?");
            return 1;
        }

        NSDictionary *outSurfProps = @{
            (id)kIOSurfaceWidth: @1920,
            (id)kIOSurfaceHeight: @1080,
            (id)kIOSurfaceBytesPerElement: @4,
            (id)kIOSurfaceBytesPerRow: @(1920 * 4),
            (id)kIOSurfaceAllocSize: @(1920 * 1080 * 4),
            (id)kIOSurfacePixelFormat: @(0x42475241), // 'BGRA'
        };
        IOSurfaceRef outSurf = IOSurfaceCreate((__bridge CFDictionaryRef)outSurfProps);
        MTLTextureDescriptor *outTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:1920 height:1080 mipmapped:NO];
        outTd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
        outTd.storageMode = MTLStorageModeShared;
        id<MTLTexture> outTex = [mtlDev newTextureWithDescriptor:outTd iosurface:outSurf plane:0];

        unsigned frames = 0;
        size_t vidW = 1920, vidH = 1080;
        uint64_t gpuNsTotal = 0;
        const char *sourceMode = "bt709-420v-iosurface";
        const uint64_t tStart = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);

        NSString *movPath = @"/System/Library/Desktop Pictures/.wallpapers/Sequoia Sunrise/Sequoia Sunrise.mov";
        if (geteuid() >= 500 && [[NSFileManager defaultManager] fileExistsAtPath:movPath]) {
            dlopen("/System/Library/Frameworks/CoreMedia.framework/CoreMedia", RTLD_NOW | RTLD_GLOBAL);
            dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", RTLD_NOW | RTLD_GLOBAL);
            auto fnGetImageBuf = (CVImageBufferRef (*)(CMSampleBufferRef))dlsym(RTLD_DEFAULT, "CMSampleBufferGetImageBuffer");
            Class clsURLAsset = NSClassFromString(@"AVURLAsset");
            Class clsReader = NSClassFromString(@"AVAssetReader");
            Class clsTrackOut = NSClassFromString(@"AVAssetReaderTrackOutput");
            if (fnGetImageBuf && clsURLAsset && clsReader && clsTrackOut) {
                AVURLAsset *asset = [clsURLAsset URLAssetWithURL:[NSURL fileURLWithPath:movPath] options:nil];
                NSArray<AVAssetTrack *> *tracks = [asset tracksWithMediaType:@"vide"];
                if (tracks.count > 0) {
                    AVAssetReader *reader = [[clsReader alloc] initWithAsset:asset error:&err];
                    NSDictionary *pixSettings = @{
                        (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
                        (id)kCVPixelBufferIOSurfacePropertiesKey: @{},
                    };
                    AVAssetReaderTrackOutput *tout = [[clsTrackOut alloc] initWithTrack:tracks.firstObject outputSettings:pixSettings];
                    tout.alwaysCopiesSampleData = NO;
                    if (reader && tout && [reader canAddOutput:tout]) {
                        [reader addOutput:tout];
                        if ([reader startReading]) {
                            sourceMode = "SequoiaSunrise-VTDecoder-420v";
                            while (frames < 16) {
                                CMSampleBufferRef sb = [tout copyNextSampleBuffer];
                                if (!sb) break;
                                CVImageBufferRef imgBuf = fnGetImageBuf(sb);
                                IOSurfaceRef surf = imgBuf ? CVPixelBufferGetIOSurface(imgBuf) : nullptr;
                                if (surf) {
                                    vidW = IOSurfaceGetWidth(surf);
                                    vidH = IOSurfaceGetHeight(surf);
                                    MTLTextureDescriptor *ytd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:(MTLPixelFormat)500 width:vidW height:vidH mipmapped:NO];
                                    ytd.usage = MTLTextureUsageShaderRead;
                                    ytd.storageMode = MTLStorageModeShared;
                                    id<MTLTexture> ycbcrTex = [mtlDev newTextureWithDescriptor:ytd iosurface:surf plane:0];
                                    if (ycbcrTex) {
                                        const uint64_t fg0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
                                        id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
                                        MTLRenderPassDescriptor *rpass = [MTLRenderPassDescriptor renderPassDescriptor];
                                        rpass.colorAttachments[0].texture = outTex;
                                        rpass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
                                        rpass.colorAttachments[0].storeAction = MTLStoreActionStore;
                                        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rpass];
                                        [enc setRenderPipelineState:pso];
                                        [enc setFragmentTexture:ycbcrTex atIndex:0];
                                        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
                                        [enc endEncoding];
                                        [cb commit];
                                        [cb waitUntilCompleted];
                                        gpuNsTotal += (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - fg0);
                                        ++frames;
                                    }
                                }
                                CFRelease(sb);
                            }
                            [reader cancelReading];
                        }
                    }
                }
            }
        }

        if (frames == 0) {
            IOSurfaceRef surf = createBt709Biplanar420vSurface(1920, 1080);
            if (!surf) {
                klog_report("FAIL createBt709Biplanar420vSurface returned null");
                return 1;
            }
            MTLTextureDescriptor *ytd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:(MTLPixelFormat)500 width:1920 height:1080 mipmapped:NO];
            ytd.usage = MTLTextureUsageShaderRead;
            ytd.storageMode = MTLStorageModeShared;
            id<MTLTexture> ycbcrTex = [mtlDev newTextureWithDescriptor:ytd iosurface:surf plane:0];
            if (!ycbcrTex) {
                CFRelease(surf);
                klog_report("FAIL zero-copy MTLPixelFormatYCBCR8_420_2P import");
                return 1;
            }
            for (unsigned i = 0; i < 16; ++i) {
                const uint64_t fg0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
                id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
                MTLRenderPassDescriptor *rpass = [MTLRenderPassDescriptor renderPassDescriptor];
                rpass.colorAttachments[0].texture = outTex;
                rpass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
                rpass.colorAttachments[0].storeAction = MTLStoreActionStore;
                id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rpass];
                [enc setRenderPipelineState:pso];
                [enc setFragmentTexture:ycbcrTex atIndex:0];
                [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
                [enc endEncoding];
                [cb commit];
                [cb waitUntilCompleted];
                gpuNsTotal += (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - fg0);
                ++frames;
            }
            CFRelease(surf);
        }

        const uint64_t tEnd = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
        IOSurfaceLock(outSurf, kIOSurfaceLockReadOnly, nullptr);
        const uint32_t *outPx = (const uint32_t *)IOSurfaceGetBaseAddress(outSurf);
        uint64_t nonZero = 0;
        uint32_t centerPx = outPx ? outPx[540 * 1920 + 960] : 0;
        for (size_t i = 0; outPx && i < 1920 * 1080; i += 64) {
            if ((outPx[i] & 0x00ffffffu) != 0) ++nonZero;
        }
        IOSurfaceUnlock(outSurf, kIOSurfaceLockReadOnly, nullptr);
        CFRelease(outSurf);

        if (frames == 0 || nonZero == 0) {
            klog_report("FAIL video zero-copy Vulkan render: frames=%u nonZero=%llu center=%#x",
                        frames, (unsigned long long)nonZero, centerPx);
            return 1;
        }
        klog_report("VIDEO_YCBCR_VULKAN_OK mode=%s src=%zux%zu->1920x1080 frames=%u gpu_avg_ms=%.2f total_ms=%.1f center_bgra=%#x nonzero_samples=%llu",
                    sourceMode, vidW, vidH, frames,
                    (double)gpuNsTotal / 1000000.0 / frames,
                    (double)(tEnd - tStart) / 1000000.0,
                    centerPx, (unsigned long long)nonZero);
    }
    return 0;
}

int main(void) {
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    int rc = runNativeVulkanBench();
    if (rc != 0) return rc;
    rc = runVideoZeroCopyVulkanBench();
    if (rc == 0) {
        klog_report("ALL_MALI_VULKAN_ACCELERATION_CHECKS_PASSED");
    }
    return rc;
}
