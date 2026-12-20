package imgui_impl_vulkan

import imgui from "vendor:imgui"
import vulkan as vk from "vendor:vulkan"

/*
 * Internal / Miscellaneous Vulkan Helpers, upstream's ImGui_ImplVulkanH_*: used by the example. Used by
 * multi-viewport features. PROBABLY NOT used by your own engine/app.
 *
 * You probably do NOT need to use or care about those functions.
 * WE DO NOT PROVIDE STRONG GUARANTEES OF BACKWARD/FORWARD COMPATIBILITY.
 * Those functions only exist because:
 *   1) they facilitate the readability and maintenance of the multiple main.cpp example files.
 *   2) the multi-viewport / platform window implementation needs them internally.
 * Your engine/app will likely _already_ have code to set up all that stuff (swap chain, render pass, frame buffers,
 * etc.). The h_* functions should NOT interact with any of the state used by the regular functions.
 */

/** Whether all of imgui_impl_vulkan_helpers.hsc is ported. */
IMGUI_IMPL_VULKAN_HELPERS_PORTED :: false

/**
 * Helper structure to hold the data needed by one rendering frame
 * (Used by example's main.cpp. Used by multi-viewport features. Probably NOT used by your own engine/app.)
 */
HFrame :: struct {
    CommandPool    : vk.VkCommandPool,
    CommandBuffer  : vk.VkCommandBuffer,
    Fence          : vk.VkFence,
    Backbuffer     : vk.VkImage,
    BackbufferView : vk.VkImageView,
    Framebuffer    : vk.VkFramebuffer,
}

/** The semaphores one frame in flight waits on and signals. */
HFrameSemaphores :: struct {
    ImageAcquiredSemaphore : vk.VkSemaphore,
    RenderCompleteSemaphore : vk.VkSemaphore,
}

/**
 * Helper structure to hold the data needed by one rendering context into one OS window
 * (Used by example's main.cpp. Used by multi-viewport features. Probably NOT used by your own engine/app.)
 * Its defaults are upstream's constructor's.
 */
HWindow :: struct {
    // Input
    UseDynamicRendering : bool,
    /** Surface created and destroyed by caller. */
    Surface : vk.VkSurfaceKHR,
    SurfaceFormat : vk.VkSurfaceFormatKHR,
    /**
     * Upstream: VK_PRESENT_MODE_MAX_ENUM_KHR, to ensure we get an error if user doesn't set this; vendor:vulkan's
     * enum has no MAX_ENUM, so None stands for it.
     */
    PresentMode : vk.VkPresentModeKHR?,
    /**
     * RenderPass creation: main attachment description. A format of VK_FORMAT_UNDEFINED will automatically use
     * SurfaceFormat.format.
     */
    AttachmentDesc : vk.VkAttachmentDescription = vk.VkAttachmentDescription.{
        format = .VK_FORMAT_UNDEFINED,
        samples = vk.VK_SAMPLE_COUNT_1_BIT,
        loadOp = .VK_ATTACHMENT_LOAD_OP_CLEAR,
        storeOp = .VK_ATTACHMENT_STORE_OP_STORE,
        stencilLoadOp = .VK_ATTACHMENT_LOAD_OP_DONT_CARE,
        stencilStoreOp = .VK_ATTACHMENT_STORE_OP_DONT_CARE,
        initialLayout = .VK_IMAGE_LAYOUT_UNDEFINED,
        finalLayout = .VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
    },
    /** RenderPass creation: clear value when using VK_ATTACHMENT_LOAD_OP_CLEAR. */
    ClearValue : vk.VkClearValue,

    // Internal
    /** Generally same as passed to h_create_or_resize_window() */
    Width      : i32,
    Height     : i32,
    Swapchain  : vk.VkSwapchainKHR,
    RenderPass : vk.VkRenderPass,
    /** Current frame being rendered to (0 <= FrameIndex < FrameInFlightCount) */
    FrameIndex : u32,
    /**
     * Number of simultaneous in-flight frames (returned by vkGetSwapchainImagesKHR, usually derived from
     * min_image_count)
     */
    ImageCount : u32,
    /** Number of simultaneous in-flight frames + 1, to be able to use it in vkAcquireNextImageKHR */
    SemaphoreCount : u32,
    /** Current set of swapchain wait semaphores we're using (needs to be distinct from per frame data) */
    SemaphoreIndex : u32,
    Frames : HFrame[..],
    FrameSemaphores : HFrameSemaphores[..],
}

/**
 * The surface's first format of request_formats (in their order) with request_color_space, or the surface's first
 * format when none is; any of them when the surface reports VK_FORMAT_UNDEFINED.
 */
h_select_surface_format :: fn(
    physical_device : vk.VkPhysicalDevice,
    surface : vk.VkSurfaceKHR,
    request_formats : vk.VkFormat[],
    request_color_space : vk.VkColorSpaceKHR
) -> vk.VkSurfaceFormatKHR {
    not_ported("ImGui_ImplVulkanH_SelectSurfaceFormat isn't ported")
}

/** The first of request_modes the surface has, or VK_PRESENT_MODE_FIFO_KHR, which is always available. */
h_select_present_mode :: fn(
    physical_device : vk.VkPhysicalDevice,
    surface : vk.VkSurfaceKHR,
    request_modes : vk.VkPresentModeKHR[]
) -> vk.VkPresentModeKHR {
    not_ported("ImGui_ImplVulkanH_SelectPresentMode isn't ported")
}

/**
 * The instance's first discrete GPU, or its first device when it has none; VK_NULL_HANDLE when it has no devices.
 * Upstream's require_descriptor_heap isn't ported, with descriptor heap mode.
 */
h_select_physical_device :: fn(instance : vk.VkInstance) -> vk.VkPhysicalDevice {
    not_ported("ImGui_ImplVulkanH_SelectPhysicalDevice isn't ported")
}

/** The device's first queue family with graphics, or 0xFFFFFFFF if none has. */
h_select_queue_family_index :: fn(physical_device : vk.VkPhysicalDevice) -> u32 {
    not_ported("ImGui_ImplVulkanH_SelectQueueFamilyIndex isn't ported")
}

/** Make each frame's command pool, buffer and fence, and each frame's semaphores. */
h_create_window_command_buffers :: fn(
    physical_device : vk.VkPhysicalDevice,
    device : vk.VkDevice,
    wd : ptr[mut HWindow],
    queue_family : u32,
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    not_ported("ImGui_ImplVulkanH_CreateWindowCommandBuffers isn't ported")
}

/** How many swap chain images a present mode needs: 3 for mailbox, 2 for FIFO and FIFO relaxed, 1 for immediate. */
h_get_min_image_count_from_present_mode :: fn(present_mode : vk.VkPresentModeKHR) -> i32 {
    not_ported("ImGui_ImplVulkanH_GetMinImageCountFromPresentMode isn't ported")
}

/**
 * Make wd's swap chain anew, w by h (or the surface's own extent when it has one), waiting for the device first, and
 * its render pass (unless UseDynamicRendering), image views and framebuffers; the old one is destroyed.
 */
h_create_window_swap_chain :: fn(
    physical_device : vk.VkPhysicalDevice,
    device : vk.VkDevice,
    wd : ptr[mut HWindow],
    allocator : ptr[vk.VkAllocationCallbacks]?,
    w : i32,
    h : i32,
    min_image_count : u32,
    image_usage : vk.VkImageUsageFlags
) {
    not_ported("ImGui_ImplVulkanH_CreateWindowSwapChain isn't ported")
}

/**
 * Create or resize window: its swap chain, then its command buffers.
 *
 * @param wd Its Surface, SurfaceFormat and PresentMode set by the caller.
 */
h_create_or_resize_window :: fn(
    instance : vk.VkInstance,
    physical_device : vk.VkPhysicalDevice,
    device : vk.VkDevice,
    wd : ptr[mut HWindow],
    queue_family : u32,
    allocator : ptr[vk.VkAllocationCallbacks]?,
    width : i32,
    height : i32,
    min_image_count : u32,
    image_usage : vk.VkImageUsageFlags
) {
    not_ported("ImGui_ImplVulkanH_CreateOrResizeWindow isn't ported")
}

/** Destroy all of wd but its Surface, which the caller destroys, waiting for the device first, and zero it. */
h_destroy_window :: fn(
    instance : vk.VkInstance,
    device : vk.VkDevice,
    wd : ptr[mut HWindow],
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    not_ported("ImGui_ImplVulkanH_DestroyWindow isn't ported")
}

/** Destroy a frame's fence, command buffer and pool, image view and framebuffer. */
h_destroy_frame :: fn(device : vk.VkDevice, fd : ptr[mut HFrame], allocator : ptr[vk.VkAllocationCallbacks]?) {
    not_ported("ImGui_ImplVulkanH_DestroyFrame isn't ported")
}

/** Destroy a frame's two semaphores. */
h_destroy_frame_semaphores :: fn(
    device : vk.VkDevice,
    fsd : ptr[mut HFrameSemaphores],
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    not_ported("ImGui_ImplVulkanH_DestroyFrameSemaphores isn't ported")
}

/** Destroy every viewport's render buffers. */
h_destroy_all_viewports_render_buffers :: fn(
    g : ptr[mut imgui.ImGuiContext],
    device : vk.VkDevice,
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    not_ported("ImGui_ImplVulkanH_DestroyAllViewportsRenderBuffers isn't ported")
}

/**
 * Access to Vulkan objects associated with a viewport (e.g. to export a screenshot): its HWindow, or None when the
 * backend has no data for it.
 */
h_get_window_data_from_viewport :: fn(viewport : ptr[mut imgui.ImGuiViewport]) -> ptr[mut HWindow]? {
    not_ported("ImGui_ImplVulkanH_GetWindowDataFromViewport isn't ported")
}
