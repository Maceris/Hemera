package imgui_impl_vulkan

import runtime from "base:runtime"
import imgui from "vendor:imgui"
import vulkan as vk from "vendor:vulkan"

/*
 * dear imgui: Renderer Backend for Vulkan, from upstream's backends/imgui_impl_vulkan.cpp and .h. This needs to be used
 * along with a Platform Backend (backends/window).
 *
 * Implemented features:
 *  [!] Renderer: User texture binding. Use a VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE 'VkDescriptorSet' as texture identifier.
 *      Register it with add_texture().
 *  [X] Renderer: Large meshes support (64k+ vertices) even with 16-bit indices
 *  (ImGuiBackendFlags_RendererHasVtxOffset). [X] Renderer: Texture update support for the dynamic font atlas
 *  (ImGuiBackendFlags_RendererHasTextures). [X] Renderer: Expose selected render state for draw callbacks to use.
 *  Access with get_render_state(). [x] Renderer: Multi-viewport / platform windows. With issues (flickering when
 *  creating a new viewport).
 *
 * Upstream's descriptor heap mode (VK_EXT_descriptor_heap: UseDescriptorHeap, DescriptorHeapInfo,
 * BindDescriptorHeaps and ImGui_ImplVulkanH_HeapAllocator) isn't ported: vendor:vulkan's registry, 1.3.268, is older
 * than the extension. Nor is IMGUI_IMPL_VULKAN_USE_LOADER, or Volk: vendor:vulkan links the loader, as upstream's
 * default build does. Dynamic rendering always is, as with VK_VERSION_1_3 defined.
 *
 * Every function that reads upstream's current context (through GetBackendData, GetIO or GetPlatformIO) takes the
 * context, g, first, as the library's do; a draw callback, which has none, reaches it through its draw list's shared
 * data, parent_list._data.context_.
 *
 * Helper ImGui_ImplVulkanH_XXX functions and structures (h_*, H*, in imgui_impl_vulkan_helpers.hsc) are only used by
 * the example and by the backend itself, but should PROBABLY NOT be used by your own engine/app code.
 */

/** Whether all of imgui_impl_vulkan.hsc is ported: its renderer, textures, pipelines, init and shutdown. */
IMGUI_IMPL_VULKAN_PORTED :: false

// Backend uses a small number of descriptors per font atlas + as many as additional calls done to add_texture().
/** Minimum per atlas */
IMGUI_IMPL_VULKAN_MINIMUM_SAMPLED_IMAGE_POOL_SIZE :: 8
/** Minimum for linear + nearest */
IMGUI_IMPL_VULKAN_MINIMUM_SAMPLER_POOL_SIZE :: 2

/** Specify settings to create pipeline and swapchain */
PipelineInfo :: struct {
    // For Main viewport only
    /** Ignored if using dynamic rendering */
    RenderPass : vk.VkRenderPass,

    // For Main and Secondary viewports
    Subpass : u32,
    /** 0 defaults to VK_SAMPLE_COUNT_1_BIT */
    MSAASamples : vk.VkSampleCountFlagBits,
    /** Optional, allows to insert more dynamic states into our VkPipeline */
    ExtraDynamicStates : vk.VkDynamicState[..],
    /**
     * Optional. Upstream: valid if .sType == VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO_KHR; vendor:vulkan's
     * structs start with their sType set, so it's set here when given.
     */
    PipelineRenderingCreateInfo : vk.VkPipelineRenderingCreateInfo?,

    // For Secondary viewports only (created/managed by backend)
    /**
     * Extra flags for vkCreateSwapchainKHR() calls for secondary viewports. We automatically add
     * VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT. You can add e.g. VK_IMAGE_USAGE_TRANSFER_SRC_BIT if you need to capture from
     * viewports.
     */
    SwapChainImageUsage : vk.VkImageUsageFlags,
}

/*
 * Initialization data, for init()
 * - About descriptor pool:
 *   - A VkDescriptorPool must be created with VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT, and must
 *     contain room for enough VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE and VK_DESCRIPTOR_TYPE_SAMPLER descriptors (see
 *     IMGUI_IMPL_VULKAN_MINIMUM_* above).
 *   - As a convenience, by setting DescriptorPoolSize > 0 the backend will create one for you.
 * - About dynamic rendering:
 *   - When using dynamic rendering, set UseDynamicRendering=true + fill PipelineInfoMain.PipelineRenderingCreateInfo.
 *   - PipelineRenderingCreateInfo may describe multiple color attachments: we render to the first one and leave the
 *     others untouched. This requires the 'independentBlend' device feature.
 */
/** Initialization data, for init(); zeroed, as upstream asks, by its defaults. */
InitInfo :: struct {
    /**
     * Fill with API version of Instance, e.g. VK_API_VERSION_1_3 or your value of VkApplicationInfo::apiVersion. May
     * be lower than header version (VK_HEADER_VERSION_COMPLETE); 0 is taken as that.
     */
    ApiVersion     : u32,
    Instance       : vk.VkInstance,
    PhysicalDevice : vk.VkPhysicalDevice,
    Device         : vk.VkDevice,
    QueueFamily    : u32,
    Queue          : vk.VkQueue,
    /** See requirements in note above; ignored if using DescriptorPoolSize > 0 */
    DescriptorPool : vk.VkDescriptorPool,
    /** Optional: set to create internal ImageView descriptor pool automatically instead of using DescriptorPool. */
    DescriptorPoolSize : u32,
    /** >= 2 */
    MinImageCount : u32,
    /** >= MinImageCount */
    ImageCount : u32,
    /** Optional */
    PipelineCache : vk.VkPipelineCache,

    // Pipeline
    /** Infos for Main Viewport (created by app/user) */
    PipelineInfoMain : PipelineInfo,
    /** Infos for Secondary Viewports (created by backend) */
    PipelineInfoForViewports : PipelineInfo,

    // (Optional) Dynamic Rendering
    /**
     * Need to explicitly enable VK_KHR_dynamic_rendering extension to use this, even for Vulkan 1.3 + setup
     * PipelineInfoMain.PipelineRenderingCreateInfo and PipelineInfoViewports.PipelineRenderingCreateInfo.
     */
    UseDynamicRendering : bool,

    // (Optional) Allocation, Debugging
    Allocator : ptr[vk.VkAllocationCallbacks]?,
    CheckVkResultFn : (fn(err : vk.VkResult))?,
    /**
     * Minimum allocation size. Set to 1024*1024 to satisfy zealous best practices validation layer and waste a little
     * memory.
     */
    MinAllocationSize : vk.VkDeviceSize,

    /*
     * (Optional) Customize default vertex/fragment shaders.
     * - Upstream: if .sType == VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO we use specified structs, otherwise we use
     *   defaults; vendor:vulkan's structs start with their sType set, so here they're used when given.
     * - Shader inputs/outputs need to match ours. Code/data pointed to by the structure needs to survive for the whole
     *   duration of backend usage.
     */
    CustomShaderVertCreateInfo : vk.VkShaderModuleCreateInfo?,
    CustomShaderFragCreateInfo : vk.VkShaderModuleCreateInfo?,
}

/*
 * [BETA] Selected render state data shared with callbacks.
 * This is temporarily stored in platform_io.renderer_render_state during the render_draw_data() call.
 * (Please open an issue if you feel you need access to more data)
 */
/** The render state a draw callback can read during render_draw_data(), from get_render_state(). */
RenderState :: struct {
    CommandBuffer : vk.VkCommandBuffer,
    Pipeline : vk.VkPipeline,
    PipelineLayout : vk.VkPipelineLayout,
}

/**
 * The Vulkan functions the backend finds by name: the dynamic rendering commands, core in 1.3 and KHR before it.
 * Upstream keeps one set loaded in a global, g_Functions, which init copies; Hemera has no mutable globals, so
 * load_functions fills the caller's, which init is given.
 */
Functions :: struct {
    /** VK_NULL_HANDLE if loaded before device creation. */
    Device : vk.VkDevice,
    // Extra functions loaded manually even if user is not using a custom loader.
    pfn_vkCmdBeginRenderingKHR : vk.PFN_vkCmdBeginRenderingKHR?,
    pfn_vkCmdEndRenderingKHR : vk.PFN_vkCmdEndRenderingKHR?,
}

/** Reusable buffers used for rendering 1 current in-flight frame, for render_draw_data() */
FrameRenderBuffers :: struct {
    VertexBufferMemory : vk.VkDeviceMemory,
    IndexBufferMemory  : vk.VkDeviceMemory,
    VertexBufferSize   : vk.VkDeviceSize,
    IndexBufferSize    : vk.VkDeviceSize,
    VertexBuffer       : vk.VkBuffer,
    IndexBuffer        : vk.VkBuffer,
}

/** Each viewport will hold 1 WindowRenderBuffers */
WindowRenderBuffers :: struct {
    Index : u32,
    Count : u32,
    FrameRenderBuffers : FrameRenderBuffers[..],
}

/** A texture as the backend keeps it, in its ImTextureData's BackendUserData. */
Texture :: struct {
    Memory        : vk.VkDeviceMemory,
    Image         : vk.VkImage,
    ImageView     : vk.VkImageView,
    DescriptorSet : vk.VkDescriptorSet,
}

/*
 * For multi-viewport support:
 * Helper structure we store in the void* RendererUserData field of each ImGuiViewport to easily retrieve our backend
 * data.
 */
/** The backend's data for a viewport, in its RendererUserData. */
ViewportData :: struct {
    /** Used by secondary viewports only */
    Window : HWindow,
    /** Used by all viewports */
    RenderBuffers : WindowRenderBuffers,
    WindowOwned : bool,
    /** Flag when viewport swapchain resized in the middle of processing a frame */
    SwapChainNeedRebuild : bool,
    /** Flag when VK_SUBOPTIMAL_KHR was returned. */
    SwapChainSuboptimal : bool,
}

/** Vulkan data: the backend's state, in io.backend_renderer_user_data. */
Data :: struct {
    VulkanInitInfo : InitInfo,
    /** == platform_io.renderer_render_state during rendering. */
    RenderState                : ptr[mut RenderState]?,
    BufferMemoryAlignment      : vk.VkDeviceSize = 256,
    NonCoherentAtomSize        : vk.VkDeviceSize = 64,
    PipelineCreateFlags        : vk.VkPipelineCreateFlags,
    DescriptorSetLayoutTexture : vk.VkDescriptorSetLayout,
    DescriptorSetLayoutSampler : vk.VkDescriptorSetLayout,
    PipelineLayout             : vk.VkPipelineLayout,
    /** pipeline for main render pass (created by app) */
    Pipeline : vk.VkPipeline,
    /** pipeline for secondary viewports (created by backend) */
    PipelineForViewports : vk.VkPipeline,
    ShaderModuleVert     : vk.VkShaderModule,
    ShaderModuleFrag     : vk.VkShaderModule,
    DescriptorPool       : vk.VkDescriptorPool,
    /** Deep copy of format array */
    PipelineRenderingCreateInfoColorAttachmentFormats : vk.VkFormat[..],

    // Texture management
    SamplersCreated  : bool,
    SamplerLinear    : vk.VkSampler,
    SamplerNearest   : vk.VkSampler,
    SamplerLinearDS  : vk.VkDescriptorSet,
    SamplerNearestDS : vk.VkDescriptorSet,
    TexCommandPool   : vk.VkCommandPool,
    TexCommandBuffer : vk.VkCommandBuffer,

    /** Vulkan function pointers loaded for this context */
    Functions : Functions,
}

// [SECTION] FUNCTIONS

/** The backend's data, or None before init() or after shutdown(). */
get_backend_data :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut Data]? {
    not_ported("ImGui_ImplVulkan_GetBackendData isn't ported")
}

/**
 * The render state, during render_draw_data() (for a draw callback); None outside it.
 */
get_render_state :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut RenderState]? {
    not_ported("ImGui_ImplVulkan_GetRenderState isn't ported")
}

/**
 * The index of the device's first memory type with all of properties among type_bits, or 0xFFFFFFFF if none has.
 */
memory_type :: fn(
    physical_device : vk.VkPhysicalDevice,
    properties : vk.VkMemoryPropertyFlags,
    type_bits : u32
) -> u32 {
    not_ported("ImGui_ImplVulkan_MemoryType isn't ported")
}

/** Pass a result to InitInfo.CheckVkResultFn, if the backend is initialized and has one. */
check_vk_result :: fn(g : ptr[mut imgui.ImGuiContext], err : vk.VkResult) {
    not_ported("check_vk_result isn't ported")
}

/** Same as IM_MEMALIGN(). 'alignment' must be a power of two. */
align_buffer_size :: fn(size : vk.VkDeviceSize, alignment : vk.VkDeviceSize) -> vk.VkDeviceSize {
    not_ported("AlignBufferSize isn't ported")
}

/**
 * Destroy a buffer and its memory, if there are any, and make them anew of at least new_size bytes (aligned to
 * BufferMemoryAlignment, and at least MinAllocationSize), host visible.
 */
create_or_resize_buffer :: fn(
    g : ptr[mut imgui.ImGuiContext],
    buffer : ptr[mut vk.VkBuffer],
    buffer_memory : ptr[mut vk.VkDeviceMemory],
    buffer_size : ptr[mut vk.VkDeviceSize],
    new_size : vk.VkDeviceSize,
    usage : vk.VkBufferUsageFlagBits
) {
    not_ported("CreateOrResizeBuffer isn't ported")
}

/** The vertex shader uses Scale and Translate. */
PushData :: struct {
    Scale : f32[2],
    Translate : f32[2],
}

/** Bind the pipeline, buffers and viewport, and push the projection, for draw_data's commands. */
setup_render_state :: fn(
    g : ptr[mut imgui.ImGuiContext],
    draw_data : ptr[mut imgui.ImDrawData],
    pipeline : vk.VkPipeline,
    command_buffer : vk.VkCommandBuffer,
    rb : ptr[mut FrameRenderBuffers],
    fb_width : i32,
    fb_height : i32
) {
    not_ported("ImGui_ImplVulkan_SetupRenderState isn't ported")
}

/** Bind a sampler's descriptor set, for the draw commands after the callback that asked. */
set_sampler_custom :: fn(bd : ptr[mut Data], sampler_ds : vk.VkDescriptorSet) {
    not_ported("ImGui_ImplVulkan_SetSamplerCustom isn't ported")
}

/** Intentionally empty. Used as an identifier for rendering loop to call its code. Simpler to implement this way. */
draw_callback_reset_render_state :: fn(parent_list : ptr[imgui.ImDrawList], cmd : ptr[imgui.ImDrawCmd]) {}

/** platform_io.draw_callback_set_sampler_linear: sample the commands after it linearly. */
draw_callback_set_sampler_linear :: fn(parent_list : ptr[imgui.ImDrawList], cmd : ptr[imgui.ImDrawCmd]) {
    not_ported("ImGui_ImplVulkan_DrawCallback_SetSamplerLinear isn't ported")
}

/** platform_io.draw_callback_set_sampler_nearest: sample the commands after it by nearest texel. */
draw_callback_set_sampler_nearest :: fn(parent_list : ptr[imgui.ImDrawList], cmd : ptr[imgui.ImDrawCmd]) {
    not_ported("ImGui_ImplVulkan_DrawCallback_SetSamplerNearest isn't ported")
}

/**
 * Render function: record draw_data's commands into command_buffer, which must be in a render pass (or dynamic
 * rendering) the pipeline is compatible with. Textures draw_data asks for are updated first.
 *
 * @param pipeline The pipeline to draw with; VK_NULL_HANDLE for the backend's own, made for PipelineInfoMain.
 */
render_draw_data :: fn(
    g : ptr[mut imgui.ImGuiContext],
    draw_data : ptr[mut imgui.ImDrawData],
    command_buffer : vk.VkCommandBuffer,
    pipeline : vk.VkPipeline = cast[vk.VkPipeline](0)
) {
    not_ported("ImGui_ImplVulkan_RenderDrawData isn't ported")
}

/** Destroy a texture's image, view, memory and descriptor set, waiting for the queue first, and mark it destroyed. */
destroy_texture :: fn(g : ptr[mut imgui.ImGuiContext], tex : ptr[mut imgui.ImTextureData]) {
    not_ported("ImGui_ImplVulkan_DestroyTexture isn't ported")
}

/**
 * (Advanced) Use e.g. if you need to precisely control the timing of texture updates (e.g. for staged rendering), by
 * setting ImDrawData::Textures = null to handle this manually.
 * Create, update (the rects it lists) or destroy a texture as its Status asks.
 */
update_texture :: fn(g : ptr[mut imgui.ImGuiContext], tex : ptr[mut imgui.ImTextureData]) {
    not_ported("ImGui_ImplVulkan_UpdateTexture isn't ported")
}

/** Create the vertex and fragment shader modules, the custom ones if InitInfo has them, if they aren't yet. */
create_shader_modules :: fn(
    g : ptr[mut imgui.ImGuiContext],
    device : vk.VkDevice,
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    not_ported("ImGui_ImplVulkan_CreateShaderModules isn't ported")
}

/** A graphics pipeline for info's render pass and subpass, or its dynamic rendering formats. */
create_pipeline :: fn(
    g : ptr[mut imgui.ImGuiContext],
    device : vk.VkDevice,
    allocator : ptr[vk.VkAllocationCallbacks]?,
    pipeline_cache : vk.VkPipelineCache,
    info : ptr[PipelineInfo]
) -> vk.VkPipeline {
    not_ported("ImGui_ImplVulkan_CreatePipeline isn't ported")
}

/** Create a descriptor set layout of one binding of descriptor_type, for the fragment shader, into p_layout. */
create_descriptor_set_layout :: fn(
    g : ptr[mut imgui.ImGuiContext],
    p_layout : ptr[mut vk.VkDescriptorSetLayout],
    descriptor_type : vk.VkDescriptorType
) {
    not_ported("ImGui_ImplVulkan_CreateDescriptorSetLayout isn't ported")
}

/** A descriptor set from the backend's pool, holding sampler. */
create_sampler_ds :: fn(g : ptr[mut imgui.ImGuiContext], sampler : vk.VkSampler) -> vk.VkDescriptorSet {
    not_ported("ImGui_ImplVulkan_CreateSamplerDS isn't ported")
}

/**
 * Create the samplers, descriptor pool (with DescriptorPoolSize) and layouts, pipeline layout, and the main pipeline
 * when InitInfo says enough to make it.
 *
 * @return true; upstream has no failure yet.
 */
create_device_objects :: fn(g : ptr[mut imgui.ImGuiContext]) -> bool {
    not_ported("ImGui_ImplVulkan_CreateDeviceObjects isn't ported")
}

/*
 * (Advanced) Use e.g. if you need to recreate pipeline without reinitializing the backend (see #8110, #8111)
 * The main window pipeline will be created by init() if possible (== RenderPass xor (UseDynamicRendering &&
 * PipelineRenderingCreateInfo is given))
 * Else, the pipeline can be created, or re-created, using create_main_pipeline() before rendering.
 */
/** Make the main viewport's pipeline anew, for pipeline_info_in, destroying the one there was. */
create_main_pipeline :: fn(g : ptr[mut imgui.ImGuiContext], pipeline_info_in : ptr[PipelineInfo]) {
    not_ported("ImGui_ImplVulkan_CreateMainPipeline isn't ported")
}

/** Destroy every viewport's render buffers, the textures, and what create_device_objects() made. */
destroy_device_objects :: fn(g : ptr[mut imgui.ImGuiContext]) {
    not_ported("ImGui_ImplVulkan_DestroyDeviceObjects isn't ported")
}

/** A loader function: vkGetDeviceProcAddr on the device user_data is. */
get_device_proc_addr :: fn(function_name : cstring, user_data : rawptr) -> vk.PFN_vkVoidFunction? {
    not_ported("ImGui_ImplVulkan_GetDeviceProcAddr isn't ported")
}

/**
 * Find vkCmdBeginRendering and vkCmdEndRendering, the core commands first and then the KHR pair. (#5446, #8326, #8365,
 * #8600)
 */
load_dynamic_rendering_functions :: fn(
    functions : ptr[mut Functions],
    loader_func : (fn(function_name : cstring, user_data : rawptr) -> vk.PFN_vkVoidFunction?),
    user_data : rawptr
) {
    not_ported("ImGui_ImplVulkan_LoadDynamicRenderingFunctions isn't ported")
}

/** If unspecified by user, assume that ApiVersion == HeaderVersion: VK_HEADER_VERSION_COMPLETE. */
get_default_api_version :: fn() -> u32 {
    not_ported("ImGui_ImplVulkan_GetDefaultApiVersion isn't ported")
}

/**
 * Load Vulkan functions before init(), into functions, which init() is then given.
 * load_functions(&functions, api_version, device, null) uses vkGetDeviceProcAddr(). Only needed to pick the
 * functions' loader: init() loads them itself through vkGetDeviceProcAddr when it isn't given any.
 *
 * @param api_version 0 for VK_HEADER_VERSION_COMPLETE.
 * @param loader_func null for vkGetDeviceProcAddr on device, which mustn't be VK_NULL_HANDLE then.
 * @return Whether there was a loader_func to load with.
 */
load_functions :: fn(
    functions : ptr[mut Functions],
    api_version : u32,
    device : vk.VkDevice,
    loader_func : (fn(function_name : cstring, user_data : rawptr) -> vk.PFN_vkVoidFunction?)?,
    user_data : rawptr = null
) -> bool {
    not_ported("ImGui_ImplVulkan_LoadFunctions isn't ported")
}

/**
 * Set the backend up for g: its data in io.backend_renderer_user_data, its flags and draw callbacks, its device
 * objects, the main viewport's data, and the renderer's viewport functions.
 *
 * @param info Upstream's InitInfo, copied; its ApiVersion is set to the default when 0.
 * @param functions What load_functions() loaded, copied; null for init() to load them itself.
 * @return true; upstream's failure asserts.
 */
init :: fn(g : ptr[mut imgui.ImGuiContext], info : ptr[mut InitInfo], functions : ptr[Functions]? = null) -> bool {
    not_ported("ImGui_ImplVulkan_Init isn't ported")
}

/** Destroy everything init() made and the textures, waiting for nothing: the caller has the device idle. */
shutdown :: fn(g : ptr[mut imgui.ImGuiContext]) {
    not_ported("ImGui_ImplVulkan_Shutdown isn't ported")
}

/** Check the backend is initialized; nothing else, as upstream's. */
new_frame :: fn(g : ptr[mut imgui.ImGuiContext]) {
    not_ported("ImGui_ImplVulkan_NewFrame isn't ported")
}

/**
 * To override MinImageCount after initialization (e.g. if swap chain is recreated). A different count asserts, as
 * upstream's FIXME-VIEWPORT says: every viewport's swap chain would need making again.
 */
set_min_image_count :: fn(g : ptr[mut imgui.ImGuiContext], min_image_count : u32) {
    not_ported("ImGui_ImplVulkan_SetMinImageCount isn't ported")
}

/**
 * Register a texture by creating a descriptor (a VkDescriptorSet for a VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE ==
 * ImTextureID). FIXME: This is experimental in the sense that we are unsure how to best design/tackle this problem,
 * please post to https://github.com/ocornut/imgui/pull/914 if you have suggestions.
 *
 * @param image_view Kept alive by the caller until remove_texture.
 * @return The descriptor set, from the backend's pool; draw it with imgui.ImTextureRef of cast[ImTextureID](it).
 */
add_texture :: fn(
    g : ptr[mut imgui.ImGuiContext],
    image_view : vk.VkImageView,
    image_layout : vk.VkImageLayout
) -> vk.VkDescriptorSet {
    not_ported("ImGui_ImplVulkan_AddTexture isn't ported")
}

/** Free a descriptor set add_texture() gave back to the backend's pool. */
remove_texture :: fn(g : ptr[mut imgui.ImGuiContext], descriptor_set : vk.VkDescriptorSet) {
    not_ported("ImGui_ImplVulkan_RemoveTexture isn't ported")
}

/** Destroy a frame's vertex and index buffers and their memory, and zero their sizes. */
destroy_frame_render_buffers :: fn(
    device : vk.VkDevice,
    buffers : ptr[mut FrameRenderBuffers],
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    not_ported("ImGui_ImplVulkan_DestroyFrameRenderBuffers isn't ported")
}

/** Destroy each frame's buffers, and free the array. */
destroy_window_render_buffers :: fn(
    device : vk.VkDevice,
    buffers : ptr[mut WindowRenderBuffers],
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    not_ported("ImGui_ImplVulkan_DestroyWindowRenderBuffers isn't ported")
}

/** imgui's not_ported, which ends the program saying what isn't ported. */
not_ported :: fn(upstream : string, location := #caller_location) #never_returns {
    imgui.not_ported(upstream, location)
}
