package imgui_impl_vulkan

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import memory from "std:memory"
import imgui from "vendor:imgui"
import vulkan as vk from "vendor:vulkan"

/*
 * dear imgui: Renderer Backend for Vulkan, from upstream's backends/imgui_impl_vulkan.cpp and .h. This needs to be used
 * along with a Platform Backend (backends/window).
 *
 * Implemented features:
 * - [!] Renderer: User texture binding. Use a VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE 'VkDescriptorSet' as texture
 *   identifier. Register it with add_texture().
 * - [X] Renderer: Large meshes support (64k+ vertices) even with 16-bit indices
 *   (ImGuiBackendFlags_RendererHasVtxOffset).
 * - [X] Renderer: Texture update support for the dynamic font atlas (ImGuiBackendFlags_RendererHasTextures).
 * - [X] Renderer: Expose selected render state for draw callbacks to use. Access with get_render_state().
 * - [x] Renderer: Multi-viewport / platform windows. With issues (flickering when creating a new viewport).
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
IMGUI_IMPL_VULKAN_PORTED :: true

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
    /**
     * Optional, allows to insert more dynamic states into our VkPipeline. init() and create_main_pipeline() keep a
     * copy of their own, as upstream's ImVector copies itself, so the caller's array stays the caller's to free.
     */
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
    RenderState : ptr[mut RenderState]?,
    /**
     * What RenderState points at during render_draw_data(). Upstream's is a local of RenderDrawData; a pointer to the
     * stack can't be kept in the heap, so it's here.
     */
    RenderStateStorage         : RenderState,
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

/*
 * Backend data stored in io.backend_renderer_user_data to allow support for multiple Dear ImGui contexts
 * It is STRONGLY preferred that you use docking branch with multi-viewports (== single Dear ImGui context + multiple
 * windows) instead of multiple Dear ImGui contexts.
 * FIXME: multi-context support is not tested and probably dysfunctional in this backend.
 */
/**
 * The backend's data for a context.
 *
 * @param g The context; upstream reads the current one, and gives null without one, which a parameter can't be.
 * @return The data init() put in io.backend_renderer_user_data, or None before init() or after shutdown().
 */
get_backend_data :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut Data]? {
    io :: imgui.get_io(g)
    if io.backend_renderer_user_data == null {
        return null
    }
    return cast[ptr[mut Data]](io.backend_renderer_user_data)
}

/**
 * The backend's data for a context where upstream reads GetBackendData() and trusts it's there (the port's own).
 *
 * @return The data init() made; a context with none, before init() or after shutdown(), asserts.
 */
backend_data_must :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut Data] {
    return get_backend_data(g) or_else compute[ptr[mut Data]] {
            assert(false, "Context or backend not initialized! Did you call imgui_impl_vulkan.init()?")
            intrinsics.trap()
        }
}

/**
 * The render state draw callbacks read: platform_io.renderer_render_state.
 *
 * @return The state render_draw_data() set for its draw lists' callbacks, during render_draw_data() only; None
 *     outside it, as render_draw_data() clears it before it returns.
 */
get_render_state :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut RenderState]? {
    state :: imgui.get_platform_io(g).renderer_render_state
    if state == null {
        return null
    }
    return cast[ptr[mut RenderState]](state)
}

/**
 * The index of a device's first memory type with every one of properties among type_bits.
 *
 * @param properties The flags the type must have, all of them; 0 takes any of type_bits.
 * @param type_bits A bit for each memory type allowed, bit i for type i, as VkMemoryRequirements' memoryTypeBits.
 * @return The index, below the device's memoryTypeCount, or 0xFFFFFFFF if no type has them.
 */
memory_type :: fn(
    physical_device : vk.VkPhysicalDevice,
    properties : vk.VkMemoryPropertyFlags,
    type_bits : u32
) -> u32 {
    prop : vk.VkPhysicalDeviceMemoryProperties
    vk.vkGetPhysicalDeviceMemoryProperties(physical_device, &prop)
    for memory_type, i in prop.memoryTypes {
        if cast[u32](i) >= prop.memoryTypeCount {
            break
        }
        if (memory_type.propertyFlags & properties) == properties && type_bits & (cast[u32](1) << cast[u32](i)) != 0 {
            return cast[u32](i)
        }
    }
    return 0xFFFFFFFF // Unable to find memoryType
}

/**
 * Pass a Vulkan result to InitInfo.CheckVkResultFn, which may stop the program on an error.
 *
 * @param err Any result, VK_SUCCESS included: the function decides what's an error.
 */
check_vk_result :: fn(g : ptr[mut imgui.ImGuiContext], err : vk.VkResult) {
    bd :: get_backend_data(g) or_return void
    v :: &bd.VulkanInitInfo
    match v.CheckVkResultFn {
        case Some(check) => check(err)
        case None => {}
    }
}

/**
 * Same as IM_MEMALIGN(). 'alignment' must be a power of two.
 *
 * @param size A size, in bytes.
 * @param alignment The alignment, in bytes: a power of two.
 * @return size rounded up to a multiple of alignment.
 */
align_buffer_size :: fn(size : vk.VkDeviceSize, alignment : vk.VkDeviceSize) -> vk.VkDeviceSize {
    return (size + alignment - 1) & ~(alignment - 1)
}

/**
 * Make a host-visible buffer anew: the old buffer and its memory destroyed, if there are any, and a new one of at
 * least new_size bytes made and bound to new memory. Waits for nothing: the caller knows the GPU is done with the old.
 *
 * @param buffer The buffer, or 0 for none yet; the new one after.
 * @param buffer_memory Its memory, or 0 for none yet; the new memory after.
 * @param buffer_size Set to the new buffer's size, in bytes: new_size or MinAllocationSize, whichever is larger,
 *     rounded up to BufferMemoryAlignment.
 * @param new_size The size wanted, in bytes.
 * @param usage The new buffer's usage.
 */
create_or_resize_buffer :: fn(
    g : ptr[mut imgui.ImGuiContext],
    buffer : ptr[mut vk.VkBuffer],
    buffer_memory : ptr[mut vk.VkDeviceMemory],
    buffer_size : ptr[mut vk.VkDeviceSize],
    new_size : vk.VkDeviceSize,
    usage : vk.VkBufferUsageFlagBits
) {
    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    err : vk.VkResult
    if cast[u64](buffer^) != 0 {
        vk.vkDestroyBuffer(v.Device, buffer^, v.Allocator)
    }
    if cast[u64](buffer_memory^) != 0 {
        vk.vkFreeMemory(v.Device, buffer_memory^, v.Allocator)
    }

    buffer_size_aligned :: align_buffer_size(max(v.MinAllocationSize, new_size), bd.BufferMemoryAlignment)
    buffer_info := vk.VkBufferCreateInfo.{
        size = buffer_size_aligned,
        usage = usage,
        sharingMode = .VK_SHARING_MODE_EXCLUSIVE,
    }
    err = vk.vkCreateBuffer(v.Device, &buffer_info, v.Allocator, buffer)
    check_vk_result(g, err)

    req : vk.VkMemoryRequirements
    vk.vkGetBufferMemoryRequirements(v.Device, buffer^, &req)
    bd.BufferMemoryAlignment = if bd.BufferMemoryAlignment > req.alignment {
        bd.BufferMemoryAlignment
    }
    else {
        req.alignment
    }
    alloc_info := vk.VkMemoryAllocateInfo.{
        allocationSize = req.size,
        memoryTypeIndex = memory_type(v.PhysicalDevice, vk.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT, req.memoryTypeBits),
    }
    err = vk.vkAllocateMemory(v.Device, &alloc_info, v.Allocator, buffer_memory)
    check_vk_result(g, err)

    err = vk.vkBindBufferMemory(v.Device, buffer^, buffer_memory^, 0)
    check_vk_result(g, err)
    buffer_size^ = buffer_size_aligned
}

/** The vertex shader uses Scale and Translate. */
PushData :: struct {
    Scale : f32[2],
    Translate : f32[2],
}

/**
 * Record the state draw_data's commands draw with into command_buffer: the pipeline, the vertex and index buffers
 * (when there are vertices), a viewport over the framebuffer, the projection as push constants, and the linear sampler.
 *
 * @param draw_data Whose display_pos and display_size the projection maps to the framebuffer.
 * @param pipeline The pipeline bound.
 * @param command_buffer Inside the render pass or dynamic rendering the pipeline is for, during render_draw_data().
 * @param rb The frame's buffers, holding draw_data's vertices and indices.
 * @param fb_width The framebuffer's width, in pixels: above 0.
 * @param fb_height The framebuffer's height, in pixels: above 0.
 */
setup_render_state :: fn(
    g : ptr[mut imgui.ImGuiContext],
    draw_data : ptr[mut imgui.ImDrawData],
    pipeline : vk.VkPipeline,
    command_buffer : vk.VkCommandBuffer,
    rb : ptr[mut FrameRenderBuffers],
    fb_width : i32,
    fb_height : i32
) {
    bd :: backend_data_must(g)

    // Bind pipeline:
    vk.vkCmdBindPipeline(command_buffer, .VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline)

    // Bind Vertex And Index Buffer:
    if draw_data.total_vtx_count > 0 {
        vertex_buffers := vk.VkBuffer.[rb.VertexBuffer]
        vertex_offset := vk.VkDeviceSize.[0]
        vk.vkCmdBindVertexBuffers(command_buffer, 0, 1, &vertex_buffers[0], &vertex_offset[0])
        index_type :: if size_of(imgui.ImDrawIdx) == 2 {
            vk.VkIndexType.VK_INDEX_TYPE_UINT16
        }
        else {
            vk.VkIndexType.VK_INDEX_TYPE_UINT32
        }
        vk.vkCmdBindIndexBuffer(command_buffer, rb.IndexBuffer, 0, index_type)
    }

    // Setup viewport:
    viewport := vk.VkViewport.{
        x = 0,
        y = 0,
        width = cast[f32](fb_width),
        height = cast[f32](fb_height),
        minDepth = 0.0,
        maxDepth = 1.0,
    }
    vk.vkCmdSetViewport(command_buffer, 0, 1, &viewport)

    /*
     * Setup scale and translation
     * Our visible imgui space lies from draw_data.display_pos (top left) to
     * draw_data.display_pos+draw_data.display_size (bottom right). display_pos is (0,0) for single viewport apps.
     */
    pd : PushData
    pd.Scale[0] = 2.0 / draw_data.display_size.x
    pd.Scale[1] = 2.0 / draw_data.display_size.y
    pd.Translate[0] = -1.0 - draw_data.display_pos.x * pd.Scale[0]
    pd.Translate[1] = -1.0 - draw_data.display_pos.y * pd.Scale[1]
    vk.vkCmdPushConstants(
        command_buffer,
        bd.PipelineLayout,
        vk.VK_SHADER_STAGE_VERTEX_BIT,
        0,
        cast[u32](size_of(f32)) * 4,
        cast[rawptr](&pd)
    )

    // Setup sampler
    render_state :: render_state_must(bd)
    no_dynamic_offset : u32 = 0
    vk.vkCmdBindDescriptorSets(
        render_state.CommandBuffer,
        .VK_PIPELINE_BIND_POINT_GRAPHICS,
        bd.PipelineLayout,
        1,
        1,
        &bd.SamplerLinearDS,
        0,
        &no_dynamic_offset
    )
}

/**
 * The render state while render_draw_data() runs, where upstream reads bd->RenderState and trusts it's set (the
 * port's own).
 *
 * @return render_draw_data()'s state; outside it, asserts.
 */
render_state_must :: fn(bd : ptr[Data]) -> ptr[mut RenderState] {
    return bd.RenderState or_else compute[ptr[mut RenderState]] {
            assert(false, "imgui_impl_vulkan: a render state is only there during render_draw_data()")
            intrinsics.trap()
        }
}

/*
 * Draw callbacks
 * If you want to use your own sampler, you can create your own callbacks and access data via get_render_state().
 */
/**
 * Bind a sampler's descriptor set (set 1) for the draw commands after the callback that asked, during
 * render_draw_data().
 *
 * @param sampler_ds A descriptor set of DescriptorSetLayoutSampler's layout.
 */
set_sampler_custom :: fn(bd : ptr[mut Data], sampler_ds : vk.VkDescriptorSet) {
    render_state :: render_state_must(bd)
    descriptor_set := sampler_ds
    no_dynamic_offset : u32 = 0
    vk.vkCmdBindDescriptorSets(
        render_state.CommandBuffer,
        .VK_PIPELINE_BIND_POINT_GRAPHICS,
        render_state.PipelineLayout,
        1,
        1,
        &descriptor_set,
        0,
        &no_dynamic_offset
    )
}

/**
 * Intentionally empty. Used as an identifier for rendering loop to call its code. Simpler to implement this way.
 * platform_io.draw_callback_reset_render_state: render_draw_data() sets its render state up again where it finds it.
 */
draw_callback_reset_render_state :: fn(parent_list : ptr[imgui.ImDrawList], cmd : ptr[imgui.ImDrawCmd]) {}

/**
 * platform_io.draw_callback_set_sampler_linear: sample the textures of the draw commands after it bilinearly.
 *
 * @param parent_list The draw list it's in, whose shared data reaches the context (upstream reads the current one).
 */
draw_callback_set_sampler_linear :: fn(parent_list : ptr[imgui.ImDrawList], cmd : ptr[imgui.ImDrawCmd]) {
    bd :: backend_data_must(draw_list_context(parent_list))
    set_sampler_custom(bd, bd.SamplerLinearDS)
}

/**
 * platform_io.draw_callback_set_sampler_nearest: sample the textures of the draw commands after it by nearest texel.
 *
 * @param parent_list The draw list it's in, whose shared data reaches the context (upstream reads the current one).
 */
draw_callback_set_sampler_nearest :: fn(parent_list : ptr[imgui.ImDrawList], cmd : ptr[imgui.ImDrawCmd]) {
    bd :: backend_data_must(draw_list_context(parent_list))
    set_sampler_custom(bd, bd.SamplerNearestDS)
}

/**
 * The context a draw list draws for, through its shared data, where upstream's draw callbacks read the current one
 * (the port's own).
 *
 * @return The context; a list with no shared data or a shared data with no context, which no list a context drew has,
 *     asserts.
 */
draw_list_context :: fn(parent_list : ptr[imgui.ImDrawList]) -> ptr[mut imgui.ImGuiContext] {
    return imgui.draw_list_data(parent_list).context_ or_else compute[ptr[mut imgui.ImGuiContext]] {
            assert(false, "imgui_impl_vulkan: a draw list with no context")
            intrinsics.trap()
        }
}

/**
 * Render function: record draw_data's commands into command_buffer: the textures draw_data lists brought up to date
 * first (which submits to the queue and waits), then its vertices and indices uploaded into the owner viewport's next
 * frame buffers, and a draw for each command, its clip rectangle a scissor; user callbacks are called in order. Leaves
 * the scissor at the whole framebuffer. Draws nothing for a framebuffer of no pixels (a minimized window).
 *
 * @param draw_data From render(), with an owner viewport init() or the viewport functions gave renderer data.
 * @param command_buffer Recording, inside a render pass (or dynamic rendering) the pipeline is compatible with; one
 *     loaded from the heap (a field of the caller's), as it's #escaping.
 * @param pipeline The pipeline to draw with; VK_NULL_HANDLE (0) for the backend's own, made for PipelineInfoMain.
 */
render_draw_data :: fn(
    g : ptr[mut imgui.ImGuiContext],
    draw_data : ptr[mut imgui.ImDrawData],
    // Hemera: #escaping, as a handle parameter is a local value and the render state keeps it (a handle from the heap)
    command_buffer #escaping : vk.VkCommandBuffer,
    pipeline : vk.VkPipeline = cast[vk.VkPipeline](0)
) {
    /*
     * Avoid rendering when minimized, scale coordinates for retina displays (screen coordinates != framebuffer
     * coordinates)
     */
    fb_width :: cast[i32](draw_data.display_size.x * draw_data.framebuffer_scale.x + 0.5)
    fb_height :: cast[i32](draw_data.display_size.y * draw_data.framebuffer_scale.y + 0.5)
    if fb_width <= 0 || fb_height <= 0 {
        return void
    }

    /*
     * Catch up with texture updates. Most of the times, the list will have 1 element with an OK status, aka nothing to
     * do. (This almost always points to imgui.get_platform_io().textures[] but is part of ImDrawData to allow
     * overriding or disabling texture updates).
     */
    match draw_data.textures {
        case Some(textures) => {
            for tex in textures^ {
                if tex.status != .OK {
                    update_texture(g, tex)
                }
            }
        }
        case None => {}
    }

    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    draw_pipeline :: if cast[u64](pipeline) == 0 { bd.Pipeline } else { pipeline }

    // Allocate array to store enough vertex/index buffers. Each unique viewport gets its own storage.
    owner_viewport :: draw_data.owner_viewport or_else compute[ptr[mut imgui.ImGuiViewport]] {
            assert(false, "imgui_impl_vulkan: draw data with no owner viewport")
            intrinsics.trap()
        }
    assert(
        owner_viewport.renderer_user_data != null,
        "imgui_impl_vulkan: the draw data's viewport has no renderer data"
    )
    viewport_renderer_data :: cast[ptr[mut ViewportData]](owner_viewport.renderer_user_data)
    wrb :: &viewport_renderer_data.RenderBuffers
    if wrb.FrameRenderBuffers.count == 0 {
        wrb.Index = 0
        wrb.Count = v.ImageCount
        // Grown with zeroed elements, as upstream's memset leaves them
        runtime.array_resize(&wrb.FrameRenderBuffers, cast[usize](wrb.Count))
    }
    assert(wrb.Count == v.ImageCount, "imgui_impl_vulkan: the render buffers were made for another ImageCount")
    wrb.Index = (wrb.Index + 1) % wrb.Count
    // Bounds: Count is the array's count, which the checks don't know of the two fields
    if cast[usize](wrb.Index) >= wrb.FrameRenderBuffers.count {
        assert(false, "imgui_impl_vulkan: the render buffers' Count isn't their count")
        return void
    }
    rb :: &wrb.FrameRenderBuffers[wrb.Index]

    if draw_data.total_vtx_count > 0 {
        // Create or resize the vertex/index buffers
        vertex_size :: align_buffer_size(
            cast[vk.VkDeviceSize](cast[usize](draw_data.total_vtx_count) * size_of(imgui.ImDrawVert)),
            bd.BufferMemoryAlignment
        )
        index_size :: align_buffer_size(
            cast[vk.VkDeviceSize](cast[usize](draw_data.total_idx_count) * size_of(imgui.ImDrawIdx)),
            bd.BufferMemoryAlignment
        )
        if cast[u64](rb.VertexBuffer) == 0 || rb.VertexBufferSize < vertex_size {
            create_or_resize_buffer(
                g,
                &rb.VertexBuffer,
                &rb.VertexBufferMemory,
                &rb.VertexBufferSize,
                vertex_size,
                vk.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT
            )
        }
        if cast[u64](rb.IndexBuffer) == 0 || rb.IndexBufferSize < index_size {
            create_or_resize_buffer(
                g,
                &rb.IndexBuffer,
                &rb.IndexBufferMemory,
                &rb.IndexBufferSize,
                index_size,
                vk.VK_BUFFER_USAGE_INDEX_BUFFER_BIT
            )
        }

        // Upload vertex/index data into a single contiguous GPU buffer
        vtx_map : rawptr = null
        idx_map : rawptr = null
        err := vk.vkMapMemory(v.Device, rb.VertexBufferMemory, 0, vertex_size, 0, &vtx_map)
        check_vk_result(g, err)
        err = vk.vkMapMemory(v.Device, rb.IndexBufferMemory, 0, index_size, 0, &idx_map)
        check_vk_result(g, err)
        // Upstream walks two pointers through the mapped memory; here they're views of it, each list copied in order
        vtx_dst :: view_of(cast[ptr[mut imgui.ImDrawVert]](vtx_map), cast[usize](draw_data.total_vtx_count))
        idx_dst :: view_of(cast[ptr[mut imgui.ImDrawIdx]](idx_map), cast[usize](draw_data.total_idx_count))
        vtx_at := cast[usize](0)
        idx_at := cast[usize](0)
        for draw_list in draw_data.cmd_lists {
            // Bounds: the totals are the lists' counts added up, which the checks don't know
            if vtx_at <= vtx_dst.count && idx_at <= idx_dst.count {
                vtx_at += memory.copy(vtx_dst[vtx_at..<vtx_dst.count], draw_list.vtx_buffer)
                idx_at += memory.copy(idx_dst[idx_at..<idx_dst.count], draw_list.idx_buffer)
            }
        }
        range := vk.VkMappedMemoryRange.[
            vk.VkMappedMemoryRange.{memory = rb.VertexBufferMemory, size = cast[vk.VkDeviceSize](vk.VK_WHOLE_SIZE)},
            vk.VkMappedMemoryRange.{memory = rb.IndexBufferMemory, size = cast[vk.VkDeviceSize](vk.VK_WHOLE_SIZE)}
        ]
        err = vk.vkFlushMappedMemoryRanges(v.Device, 2, &range[0])
        check_vk_result(g, err)
        vk.vkUnmapMemory(v.Device, rb.VertexBufferMemory)
        vk.vkUnmapMemory(v.Device, rb.IndexBufferMemory)
    }

    // Setup render state structure (for callbacks and custom texture bindings)
    platform_io :: imgui.get_platform_io(g)
    // Upstream's render state is a local; a pointer to the stack can't be kept in the heap, so it's the data's own
    render_state :: &bd.RenderStateStorage
    render_state.CommandBuffer = command_buffer
    render_state.Pipeline = draw_pipeline
    render_state.PipelineLayout = bd.PipelineLayout
    bd.RenderState = render_state
    platform_io.renderer_render_state = cast[rawptr](render_state)

    // Setup desired Vulkan state
    setup_render_state(g, draw_data, draw_pipeline, command_buffer, rb, fb_width, fb_height)

    // Will project scissor/clipping rectangles into framebuffer space
    clip_off :: draw_data.display_pos // (0,0) unless using multi-viewports
    clip_scale :: draw_data.framebuffer_scale // (1,1) unless using retina display which are often (2,2)

    /*
     * Render command lists
     * (Because we merged all buffers into a single one, we maintain our own offset into them)
     */
    last_image_id := imgui.ImTextureID_Invalid
    global_vtx_offset : i32 = 0
    global_idx_offset : i32 = 0
    no_dynamic_offset : u32 = 0
    for draw_list in draw_data.cmd_lists {
        for &pcmd in draw_list.cmd_buffer {
            match pcmd.user_callback {
                case Some(callback) => {
                    // User callback, registered via draw_list_add_callback()
                    if callback == draw_callback_reset_render_state {
                        setup_render_state(g, draw_data, draw_pipeline, command_buffer, rb, fb_width, fb_height)
                        last_image_id = imgui.ImTextureID_Invalid
                    }
                    else {
                        callback(draw_list, pcmd)
                    }
                }
                case None => {
                    // Project scissor/clipping rectangles into framebuffer space
                    clip_min := f32.[
                        (pcmd.clip_rect.x - clip_off.x) * clip_scale.x,
                        (pcmd.clip_rect.y - clip_off.y) * clip_scale.y
                    ]
                    clip_max := f32.[
                        (pcmd.clip_rect.z - clip_off.x) * clip_scale.x,
                        (pcmd.clip_rect.w - clip_off.y) * clip_scale.y
                    ]

                    // Clamp to viewport as vkCmdSetScissor() won't accept values that are off bounds
                    if clip_min.x < 0.0 {
                        clip_min.x = 0.0
                    }
                    if clip_min.y < 0.0 {
                        clip_min.y = 0.0
                    }
                    if clip_max.x > cast[f32](fb_width) {
                        clip_max.x = cast[f32](fb_width)
                    }
                    if clip_max.y > cast[f32](fb_height) {
                        clip_max.y = cast[f32](fb_height)
                    }
                    if clip_max.x <= clip_min.x || clip_max.y <= clip_min.y {
                        continue
                    }

                    // Apply scissor/clipping rectangle
                    scissor := vk.VkRect2D.{
                        offset = vk.VkOffset2D.{x = cast[i32](clip_min.x), y = cast[i32](clip_min.y)},
                        extent = vk.VkExtent2D.{
                            width = cast[u32](clip_max.x) - cast[u32](clip_min.x),
                            height = cast[u32](clip_max.y) - cast[u32](clip_min.y),
                        },
                    }
                    vk.vkCmdSetScissor(command_buffer, 0, 1, &scissor)

                    // Bind the image descriptor set.
                    image_id :: imgui.draw_cmd_get_tex_id(pcmd)
                    assert(image_id != imgui.ImTextureID_Invalid, "imgui_impl_vulkan: a draw command with no texture")
                    if image_id != last_image_id {
                        // ImTextureID = VkDescriptorSet
                        image_ds := cast[vk.VkDescriptorSet](image_id)
                        vk.vkCmdBindDescriptorSets(
                            command_buffer,
                            .VK_PIPELINE_BIND_POINT_GRAPHICS,
                            bd.PipelineLayout,
                            0,
                            1,
                            &image_ds,
                            0,
                            &no_dynamic_offset
                        )
                        last_image_id = image_id
                    }

                    // Draw
                    vk.vkCmdDrawIndexed(
                        command_buffer,
                        pcmd.elem_count,
                        1,
                        pcmd.idx_offset + cast[u32](global_idx_offset),
                        cast[i32](pcmd.vtx_offset) + global_vtx_offset,
                        0
                    )
                }
            }
        }
        global_idx_offset += cast[i32](draw_list.idx_buffer.count)
        global_vtx_offset += cast[i32](draw_list.vtx_buffer.count)
    }
    bd.RenderState = null
    platform_io.renderer_render_state = null

    /*
     * Note: at this point both vkCmdSetViewport() and vkCmdSetScissor() have been called.
     * Our last values will leak into user/application rendering IF:
     * - Your app uses a pipeline with VK_DYNAMIC_STATE_VIEWPORT or VK_DYNAMIC_STATE_SCISSOR dynamic state
     * - And you forgot to call vkCmdSetViewport() and vkCmdSetScissor() yourself to explicitly set that state.
     * If you use VK_DYNAMIC_STATE_VIEWPORT or VK_DYNAMIC_STATE_SCISSOR you are responsible for setting the values
     * before rendering.
     * In theory we should aim to back up/restore those values but I am not sure this is possible.
     * We perform a call to vkCmdSetScissor() to set back a full viewport which is likely to fix things for 99% of users
     * but technically this is not perfect. (See github #4644)
     */
    scissor := vk.VkRect2D.{
        offset = vk.VkOffset2D.{x = 0, y = 0},
        extent = vk.VkExtent2D.{width = cast[u32](fb_width), height = cast[u32](fb_height)},
    }
    vk.vkCmdSetScissor(command_buffer, 0, 1, &scissor)
}

/**
 * Destroy a texture's image, view, memory and descriptor set, if the backend made them, and mark it destroyed (or
 * wanting to be made again, as texture_data_set_status() decides for one that still has pixels). Waits for nothing:
 * the caller knows the GPU is done with it.
 *
 * @param tex A texture update_texture() made, or one it didn't, which is only marked.
 */
destroy_texture :: fn(g : ptr[mut imgui.ImGuiContext], tex : ptr[mut imgui.ImTextureData]) {
    if tex.backend_user_data != null {
        backend_tex :: cast[ptr[mut Texture]](tex.backend_user_data)
        bd :: backend_data_must(g)
        v :: &bd.VulkanInitInfo
        assert(
            backend_tex.DescriptorSet == cast[vk.VkDescriptorSet](tex.tex_id),
            "imgui_impl_vulkan: the texture's TexID isn't its descriptor set"
        )
        remove_texture(g, backend_tex.DescriptorSet)
        vk.vkDestroyImageView(v.Device, backend_tex.ImageView, v.Allocator)
        vk.vkDestroyImage(v.Device, backend_tex.Image, v.Allocator)
        vk.vkFreeMemory(v.Device, backend_tex.Memory, v.Allocator)
        free(backend_tex)

        /*
         * Clear identifiers and mark as destroyed (in order to allow e.g. calling InvalidateDeviceObjects while
         * running)
         */
        imgui.texture_data_set_tex_id(tex, imgui.ImTextureID_Invalid)
        tex.backend_user_data = null
    }
    imgui.texture_data_set_status(tex, .Destroyed)
}

/*
 * (Advanced) Use e.g. if you need to precisely control the timing of texture updates (e.g. for staged rendering), by
 * setting ImDrawData::Textures = NULL to handle this manually.
 */
/**
 * Do what a texture's status asks: WantCreate makes its image, view and descriptor set (its TexID) and uploads all of
 * it; WantUpdates uploads its update_rect; each upload submits to the queue and waits for it. WantDestroy destroys it
 * once it's gone unused for ImageCount frames. Its status is OK after the first two.
 *
 * @param tex An RGBA32 texture; one whose status is OK is left alone.
 */
update_texture :: fn(g : ptr[mut imgui.ImGuiContext], tex : ptr[mut imgui.ImTextureData]) {
    if tex.status == .OK {
        return void
    }
    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    err : vk.VkResult

    if tex.status == .WantCreate {
        // Create and upload new texture to graphics system

        // IMGUI_DEBUG_LOG("UpdateTexture #%03d: WantCreate %dx%d\n", tex->UniqueID, tex->Width, tex->Height);
        assert(
            tex.tex_id == imgui.ImTextureID_Invalid && tex.backend_user_data == null,
            "imgui_impl_vulkan: the texture already exists"
        )
        assert(tex.format == .RGBA32, "imgui_impl_vulkan: only RGBA32 textures")
        backend_tex :: new(Texture)

        // Create the Image:
        {
            info := vk.VkImageCreateInfo.{
                imageType = .VK_IMAGE_TYPE_2D,
                format = .VK_FORMAT_R8G8B8A8_UNORM,
                extent = vk.VkExtent3D.{width = cast[u32](tex.width), height = cast[u32](tex.height), depth = 1},
                mipLevels = 1,
                arrayLayers = 1,
                samples = vk.VK_SAMPLE_COUNT_1_BIT,
                tiling = .VK_IMAGE_TILING_OPTIMAL,
                usage = vk.VK_IMAGE_USAGE_SAMPLED_BIT | vk.VK_IMAGE_USAGE_TRANSFER_DST_BIT,
                sharingMode = .VK_SHARING_MODE_EXCLUSIVE,
                initialLayout = .VK_IMAGE_LAYOUT_UNDEFINED,
            }
            err = vk.vkCreateImage(v.Device, &info, v.Allocator, &backend_tex.Image)
            check_vk_result(g, err)
            req : vk.VkMemoryRequirements
            vk.vkGetImageMemoryRequirements(v.Device, backend_tex.Image, &req)
            alloc_info := vk.VkMemoryAllocateInfo.{
                allocationSize = max(v.MinAllocationSize, req.size),
                memoryTypeIndex = memory_type(
                    v.PhysicalDevice,
                    vk.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT,
                    req.memoryTypeBits
                ),
            }
            err = vk.vkAllocateMemory(v.Device, &alloc_info, v.Allocator, &backend_tex.Memory)
            check_vk_result(g, err)
            err = vk.vkBindImageMemory(v.Device, backend_tex.Image, backend_tex.Memory, 0)
            check_vk_result(g, err)
        }

        info := vk.VkImageViewCreateInfo.{
            image = backend_tex.Image,
            viewType = .VK_IMAGE_VIEW_TYPE_2D,
            format = .VK_FORMAT_R8G8B8A8_UNORM,
            subresourceRange = vk.VkImageSubresourceRange.{
                aspectMask = vk.VK_IMAGE_ASPECT_COLOR_BIT,
                levelCount = 1,
                layerCount = 1,
            },
        }
        {
            // Create the Image View:
            err = vk.vkCreateImageView(v.Device, &info, v.Allocator, &backend_tex.ImageView)
            check_vk_result(g, err)

            // Create the Descriptor Set
            backend_tex.DescriptorSet = add_texture(g, backend_tex.ImageView, .VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
            // Store identifiers
            imgui.texture_data_set_tex_id(tex, cast[imgui.ImTextureID](backend_tex.DescriptorSet))
        }

        tex.backend_user_data = cast[rawptr](backend_tex)
    }

    if tex.status == .WantCreate || tex.status == .WantUpdates {
        backend_tex :: cast[ptr[mut Texture]](tex.backend_user_data)

        /*
         * Update full texture or selected blocks. We only ever write to textures regions which have never been used
         * before!
         * This backend choose to use tex.update_rect but you can use tex.updates[] to upload individual regions.
         * We could use the smaller rect on WantCreate but using the full rect allows us to clear the texture.
         */
        upload_x :: if tex.status == .WantCreate { 0 } else { cast[i32](tex.update_rect.x) }
        upload_y :: if tex.status == .WantCreate { 0 } else { cast[i32](tex.update_rect.y) }
        upload_w :: if tex.status == .WantCreate { tex.width } else { cast[i32](tex.update_rect.w) }
        upload_h :: if tex.status == .WantCreate { tex.height } else { cast[i32](tex.update_rect.h) }

        // Create the Upload Buffer:
        upload_buffer_memory : vk.VkDeviceMemory

        upload_buffer : vk.VkBuffer
        upload_pitch :: cast[vk.VkDeviceSize](upload_w * tex.bytes_per_pixel)
        upload_size :: align_buffer_size(cast[vk.VkDeviceSize](upload_h) * upload_pitch, bd.NonCoherentAtomSize)
        {
            buffer_info := vk.VkBufferCreateInfo.{
                size = upload_size,
                usage = vk.VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
                sharingMode = .VK_SHARING_MODE_EXCLUSIVE,
            }
            err = vk.vkCreateBuffer(v.Device, &buffer_info, v.Allocator, &upload_buffer)
            check_vk_result(g, err)
            req : vk.VkMemoryRequirements
            vk.vkGetBufferMemoryRequirements(v.Device, upload_buffer, &req)
            bd.BufferMemoryAlignment = if bd.BufferMemoryAlignment > req.alignment {
                bd.BufferMemoryAlignment
            }
            else {
                req.alignment
            }
            alloc_info := vk.VkMemoryAllocateInfo.{
                allocationSize = max(v.MinAllocationSize, req.size),
                memoryTypeIndex = memory_type(
                    v.PhysicalDevice,
                    vk.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT,
                    req.memoryTypeBits
                ),
            }
            err = vk.vkAllocateMemory(v.Device, &alloc_info, v.Allocator, &upload_buffer_memory)
            check_vk_result(g, err)
            err = vk.vkBindBufferMemory(v.Device, upload_buffer, upload_buffer_memory, 0)
            check_vk_result(g, err)
        }

        // Upload to Buffer:
        {
            map : rawptr = null
            err = vk.vkMapMemory(v.Device, upload_buffer_memory, 0, upload_size, 0, &map)
            check_vk_result(g, err)
            // Upstream copies each row through a char* into the mapped memory; here it's a view of it
            mapped :: view_of(cast[ptr[mut u8]](map), cast[usize](upload_size))
            pitch :: cast[usize](upload_pitch)
            for y in cast[i32](0)..<upload_h {
                at :: pitch * cast[usize](y)
                src :: imgui.texture_data_get_pixels_at(tex, upload_x, upload_y + y)
                /*
                 * Bounds: upload_size holds upload_h rows of pitch bytes, and the row is in the texture, which the
                 * checks don't know
                 */
                if at <= mapped.count && pitch <= src.count {
                    _ = memory.copy(mapped[at..<mapped.count], src[0..<pitch])
                }
            }
            range := vk.VkMappedMemoryRange.{memory = upload_buffer_memory, size = upload_size}
            err = vk.vkFlushMappedMemoryRanges(v.Device, 1, &range)
            check_vk_result(g, err)
            vk.vkUnmapMemory(v.Device, upload_buffer_memory)
        }

        // Start command buffer
        {
            err = vk.vkResetCommandPool(v.Device, bd.TexCommandPool, 0)
            check_vk_result(g, err)
            begin_info := vk.VkCommandBufferBeginInfo.{}
            begin_info.flags |= vk.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
            err = vk.vkBeginCommandBuffer(bd.TexCommandBuffer, &begin_info)
            check_vk_result(g, err)
        }

        // Copy to Image:
        {
            upload_barrier := vk.VkBufferMemoryBarrier.[
                vk.VkBufferMemoryBarrier.{
                    srcAccessMask = vk.VK_ACCESS_HOST_WRITE_BIT,
                    dstAccessMask = vk.VK_ACCESS_TRANSFER_READ_BIT,
                    srcQueueFamilyIndex = vk.VK_QUEUE_FAMILY_IGNORED,
                    dstQueueFamilyIndex = vk.VK_QUEUE_FAMILY_IGNORED,
                    buffer = upload_buffer,
                    offset = 0,
                    size = upload_size,
                }
            ]

            copy_barrier := vk.VkImageMemoryBarrier.[
                vk.VkImageMemoryBarrier.{
                    dstAccessMask = vk.VK_ACCESS_TRANSFER_WRITE_BIT,
                    oldLayout = if tex.status == .WantCreate {
                        vk.VkImageLayout.VK_IMAGE_LAYOUT_UNDEFINED
                    }
                    else {
                        vk.VkImageLayout.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
                    },
                    newLayout = .VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                    srcQueueFamilyIndex = vk.VK_QUEUE_FAMILY_IGNORED,
                    dstQueueFamilyIndex = vk.VK_QUEUE_FAMILY_IGNORED,
                    image = backend_tex.Image,
                    subresourceRange = vk.VkImageSubresourceRange.{
                        aspectMask = vk.VK_IMAGE_ASPECT_COLOR_BIT,
                        levelCount = 1,
                        layerCount = 1,
                    },
                }
            ]
            // The bindings take every array as a pointer, so an empty one still points at something
            no_memory_barrier := vk.VkMemoryBarrier.{}
            no_buffer_barrier := vk.VkBufferMemoryBarrier.{}
            vk.vkCmdPipelineBarrier(
                bd.TexCommandBuffer,
                vk.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT | vk.VK_PIPELINE_STAGE_HOST_BIT,
                vk.VK_PIPELINE_STAGE_TRANSFER_BIT,
                0,
                0,
                &no_memory_barrier,
                1,
                &upload_barrier[0],
                1,
                &copy_barrier[0]
            )

            region := vk.VkBufferImageCopy.{
                imageSubresource = vk.VkImageSubresourceLayers.{
                    aspectMask = vk.VK_IMAGE_ASPECT_COLOR_BIT,
                    layerCount = 1,
                },
                imageExtent = vk.VkExtent3D.{width = cast[u32](upload_w), height = cast[u32](upload_h), depth = 1},
                imageOffset = vk.VkOffset3D.{x = upload_x, y = upload_y},
            }
            vk.vkCmdCopyBufferToImage(
                bd.TexCommandBuffer,
                upload_buffer,
                backend_tex.Image,
                .VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                1,
                &region
            )

            use_barrier := vk.VkImageMemoryBarrier.[
                vk.VkImageMemoryBarrier.{
                    srcAccessMask = vk.VK_ACCESS_TRANSFER_WRITE_BIT,
                    dstAccessMask = vk.VK_ACCESS_SHADER_READ_BIT,
                    oldLayout = .VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                    newLayout = .VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                    srcQueueFamilyIndex = vk.VK_QUEUE_FAMILY_IGNORED,
                    dstQueueFamilyIndex = vk.VK_QUEUE_FAMILY_IGNORED,
                    image = backend_tex.Image,
                    subresourceRange = vk.VkImageSubresourceRange.{
                        aspectMask = vk.VK_IMAGE_ASPECT_COLOR_BIT,
                        levelCount = 1,
                        layerCount = 1,
                    },
                }
            ]
            vk.vkCmdPipelineBarrier(
                bd.TexCommandBuffer,
                vk.VK_PIPELINE_STAGE_TRANSFER_BIT,
                vk.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                0,
                0,
                &no_memory_barrier,
                0,
                &no_buffer_barrier,
                1,
                &use_barrier[0]
            )
        }

        // End command buffer
        {
            end_info := vk.VkSubmitInfo.{commandBufferCount = 1, pCommandBuffers = &bd.TexCommandBuffer}
            err = vk.vkEndCommandBuffer(bd.TexCommandBuffer)
            check_vk_result(g, err)
            err = vk.vkQueueSubmit(v.Queue, 1, &end_info, cast[vk.VkFence](0))
            check_vk_result(g, err)
        }

        err = vk.vkQueueWaitIdle(v.Queue) // FIXME-OPT: Suboptimal!
        check_vk_result(g, err)
        vk.vkDestroyBuffer(v.Device, upload_buffer, v.Allocator)
        vk.vkFreeMemory(v.Device, upload_buffer_memory, v.Allocator)

        imgui.texture_data_set_status(tex, .OK)
    }

    if tex.status == .WantDestroy && tex.unused_frames >= cast[i32](bd.VulkanInitInfo.ImageCount) {
        destroy_texture(g, tex)
    }
}

/**
 * Make the vertex and fragment shader modules, if they aren't made yet: InitInfo's custom ones where it has them,
 * the embedded SPIR-V (shaders.hsc) otherwise.
 *
 * @param device The device to make them on: InitInfo's.
 * @param allocator Vulkan's allocation callbacks, or None for its own.
 */
create_shader_modules :: fn(
    g : ptr[mut imgui.ImGuiContext],
    device : vk.VkDevice,
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    frame :: scratch_arena()
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)
    if cast[u64](bd.ShaderModuleVert) == 0 {
        vert_code :: memory.new_value(GLSL_SHADER_VERT_SPV, from_frame)
        default_vert_info :: vk.VkShaderModuleCreateInfo.{
            codeSize = GLSL_SHADER_VERT_SPV.count * size_of(u32),
            pCode = &vert_code[0],
        }
        // Upstream takes the custom one if its sType is set; here it's an optional, taken when given
        p_vert_info :: v.CustomShaderVertCreateInfo or_else default_vert_info
        err :: vk.vkCreateShaderModule(device, &p_vert_info, allocator, &bd.ShaderModuleVert)
        check_vk_result(g, err)
    }
    if cast[u64](bd.ShaderModuleFrag) == 0 {
        frag_code :: memory.new_value(GLSL_SHADER_FRAG_SPV, from_frame)
        default_frag_info :: vk.VkShaderModuleCreateInfo.{
            codeSize = GLSL_SHADER_FRAG_SPV.count * size_of(u32),
            pCode = &frag_code[0],
        }
        p_frag_info :: v.CustomShaderFragCreateInfo or_else default_frag_info
        err :: vk.vkCreateShaderModule(device, &p_frag_info, allocator, &bd.ShaderModuleFrag)
        check_vk_result(g, err)
    }
}

/**
 * An arena for what one call's Vulkan create infos point at (the port's own: upstream points them at locals).
 *
 * @return A new arena, the caller's to give to memory.free_arena; without the memory for one, asserts.
 */
scratch_arena :: fn() -> ptr[mut memory.Arena] {
    return memory.make_arena() or_else compute[ptr[mut memory.Arena]] {
            assert(false, "imgui_impl_vulkan: no memory for an arena")
            intrinsics.trap()
        }
}

/**
 * Make a graphics pipeline that draws ImDrawVert triangles with the backend's shaders (made here if they aren't yet)
 * and pipeline layout, alpha-blended into the first color attachment, its viewport and scissor dynamic.
 *
 * @param device The device to make it on: InitInfo's.
 * @param allocator Vulkan's allocation callbacks, or None for its own.
 * @param pipeline_cache A cache to make it with, or 0 for none.
 * @param info Its render pass and subpass, or with InitInfo.UseDynamicRendering its PipelineRenderingCreateInfo,
 *     which must be given then, with no pNext; its sample count (0 for 1) and extra dynamic states.
 * @return The pipeline, the caller's to destroy; what vkCreateGraphicsPipelines left (0) when it fails, after
 *     CheckVkResultFn is given the error.
 */
create_pipeline :: fn(
    g : ptr[mut imgui.ImGuiContext],
    device : vk.VkDevice,
    allocator : ptr[vk.VkAllocationCallbacks]?,
    pipeline_cache : vk.VkPipelineCache,
    info : ptr[PipelineInfo]
) -> vk.VkPipeline {
    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    create_shader_modules(g, device, allocator)
    frame :: scratch_arena()
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)

    stage :: memory.new_value(
        vk.VkPipelineShaderStageCreateInfo.[
            vk.VkPipelineShaderStageCreateInfo.{
                stage = vk.VK_SHADER_STAGE_VERTEX_BIT,
                module = bd.ShaderModuleVert,
                pName = "main",
            },
            vk.VkPipelineShaderStageCreateInfo.{
                stage = vk.VK_SHADER_STAGE_FRAGMENT_BIT,
                module = bd.ShaderModuleFrag,
                pName = "main",
            }
        ],
        from_frame
    )

    binding_desc :: memory.new_value(
        vk.VkVertexInputBindingDescription.[
            vk.VkVertexInputBindingDescription.{
                stride = cast[u32](size_of(imgui.ImDrawVert)),
                inputRate = .VK_VERTEX_INPUT_RATE_VERTEX,
            }
        ],
        from_frame
    )

    attribute_desc :: memory.new_value(
        vk.VkVertexInputAttributeDescription.[
            vk.VkVertexInputAttributeDescription.{
                location = 0,
                binding = binding_desc[0].binding,
                format = .VK_FORMAT_R32G32_SFLOAT,
                offset = cast[u32](offset_of(imgui.ImDrawVert, pos)),
            },
            vk.VkVertexInputAttributeDescription.{
                location = 1,
                binding = binding_desc[0].binding,
                format = .VK_FORMAT_R32G32_SFLOAT,
                offset = cast[u32](offset_of(imgui.ImDrawVert, uv)),
            },
            vk.VkVertexInputAttributeDescription.{
                location = 2,
                binding = binding_desc[0].binding,
                format = .VK_FORMAT_R8G8B8A8_UNORM,
                offset = cast[u32](offset_of(imgui.ImDrawVert, col)),
            }
        ],
        from_frame
    )

    vertex_info :: memory.new_value(
        vk.VkPipelineVertexInputStateCreateInfo.{
            vertexBindingDescriptionCount = 1,
            pVertexBindingDescriptions = &binding_desc[0],
            vertexAttributeDescriptionCount = 3,
            pVertexAttributeDescriptions = &attribute_desc[0],
        },
        from_frame
    )

    ia_info :: memory.new_value(
        vk.VkPipelineInputAssemblyStateCreateInfo.{topology = .VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST},
        from_frame
    )

    viewport_info :: memory.new_value(
        vk.VkPipelineViewportStateCreateInfo.{viewportCount = 1, scissorCount = 1},
        from_frame
    )

    raster_info :: memory.new_value(
        vk.VkPipelineRasterizationStateCreateInfo.{
            polygonMode = .VK_POLYGON_MODE_FILL,
            cullMode = vk.VK_CULL_MODE_NONE,
            frontFace = .VK_FRONT_FACE_COUNTER_CLOCKWISE,
            lineWidth = 1.0,
        },
        from_frame
    )

    ms_info :: memory.new_value(
        vk.VkPipelineMultisampleStateCreateInfo.{
            rasterizationSamples = if info.MSAASamples != 0 { info.MSAASamples } else { vk.VK_SAMPLE_COUNT_1_BIT },
        },
        from_frame
    )

    /*
     * Blend into the first color attachment. With dynamic rendering, other color attachments of the rendering are left
     * untouched (requires independentBlend feature).
     */
    color_attachment_count := 1
    if v.UseDynamicRendering {
        match info.PipelineRenderingCreateInfo {
            case Some(rendering) => {
                if rendering.colorAttachmentCount > 1 {
                    color_attachment_count = cast[int](rendering.colorAttachmentCount)
                }
            }
            case None => {}
        }
    }
    color_attachment : vk.VkPipelineColorBlendAttachmentState[..]
    defer runtime.array_free(&color_attachment)
    runtime.array_resize(&color_attachment, cast[usize](color_attachment_count)) // colorWriteMask = 0
    color_attachment[0] = vk.VkPipelineColorBlendAttachmentState.{
        blendEnable = true,
        srcColorBlendFactor = .VK_BLEND_FACTOR_SRC_ALPHA,
        dstColorBlendFactor = .VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA,
        colorBlendOp = .VK_BLEND_OP_ADD,
        srcAlphaBlendFactor = .VK_BLEND_FACTOR_ONE,
        dstAlphaBlendFactor = .VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA,
        alphaBlendOp = .VK_BLEND_OP_ADD,
        colorWriteMask = vk.VK_COLOR_COMPONENT_R_BIT
            | vk.VK_COLOR_COMPONENT_G_BIT
            | vk.VK_COLOR_COMPONENT_B_BIT
            | vk.VK_COLOR_COMPONENT_A_BIT,
    }
    first_attachment :: &color_attachment[0]

    depth_info :: memory.new_value(vk.VkPipelineDepthStencilStateCreateInfo.{}, from_frame)

    blend_info :: memory.new_value(
        vk.VkPipelineColorBlendStateCreateInfo.{
            attachmentCount = cast[u32](color_attachment.count),
            pAttachments = first_attachment,
        },
        from_frame
    )

    // Upstream copies the ImVector; here the copy is a new array, freed at the end
    dynamic_states : vk.VkDynamicState[..]
    defer runtime.array_free(&dynamic_states)
    runtime.array_copy(info.ExtraDynamicStates, &dynamic_states)
    runtime.array_add(&dynamic_states, vk.VkDynamicState.VK_DYNAMIC_STATE_VIEWPORT)
    runtime.array_add(&dynamic_states, vk.VkDynamicState.VK_DYNAMIC_STATE_SCISSOR)
    dynamic_state :: memory.new_value(
        vk.VkPipelineDynamicStateCreateInfo.{
            dynamicStateCount = cast[u32](dynamic_states.count),
            pDynamicStates = &dynamic_states[0],
        },
        from_frame
    )

    create_info := vk.VkGraphicsPipelineCreateInfo.{
        flags = bd.PipelineCreateFlags,
        stageCount = 2,
        pStages = &stage[0],
        pVertexInputState = vertex_info,
        pInputAssemblyState = ia_info,
        pViewportState = viewport_info,
        pRasterizationState = raster_info,
        pMultisampleState = ms_info,
        pDepthStencilState = depth_info,
        pColorBlendState = blend_info,
        pDynamicState = dynamic_state,
        layout = bd.PipelineLayout,
        renderPass = info.RenderPass,
        subpass = info.Subpass,
    }

    if v.UseDynamicRendering {
        rendering :: info.PipelineRenderingCreateInfo or_else compute[vk.VkPipelineRenderingCreateInfo] {
                assert(false, "PipelineRenderingCreateInfo must be given with UseDynamicRendering")
                intrinsics.trap()
            }
        assert(
            rendering.sType == .VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO,
            "PipelineRenderingCreateInfo::sType must be VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO_KHR"
        )
        assert(rendering.pNext == null, "PipelineRenderingCreateInfo::pNext must be nullptr")
        create_info.pNext = cast[rawptr](memory.new_value(rendering, from_frame))
        create_info.renderPass = cast[vk.VkRenderPass](0) // Just make sure it's actually nullptr.
    }
    pipeline : vk.VkPipeline
    err :: vk.vkCreateGraphicsPipelines(device, pipeline_cache, 1, &create_info, allocator, &pipeline)
    check_vk_result(g, err)
    return pipeline
}

/**
 * Make a descriptor set layout of one binding, binding 0, of one descriptor of descriptor_type, for the fragment
 * shader.
 *
 * @param p_layout Set to the layout, the backend's to destroy.
 */
create_descriptor_set_layout :: fn(
    g : ptr[mut imgui.ImGuiContext],
    p_layout : ptr[mut vk.VkDescriptorSetLayout],
    descriptor_type : vk.VkDescriptorType
) {
    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    frame :: scratch_arena()
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)

    binding :: memory.new_value(
        vk.VkDescriptorSetLayoutBinding.[
            vk.VkDescriptorSetLayoutBinding.{
                descriptorType = descriptor_type,
                descriptorCount = 1,
                stageFlags = vk.VK_SHADER_STAGE_FRAGMENT_BIT,
            }
        ],
        from_frame
    )
    info := vk.VkDescriptorSetLayoutCreateInfo.{bindingCount = 1, pBindings = &binding[0]}
    err :: vk.vkCreateDescriptorSetLayout(v.Device, &info, v.Allocator, p_layout)
    check_vk_result(g, err)
}

/**
 * A descriptor set of DescriptorSetLayoutSampler's layout holding a sampler, from the backend's pool (or
 * InitInfo.DescriptorPool when it made none).
 *
 * @param sampler The sampler, kept alive by the backend while the set is used.
 * @return The set; what vkAllocateDescriptorSets left (0) when the pool is full, after CheckVkResultFn is given the
 *     error.
 */
create_sampler_ds :: fn(g : ptr[mut imgui.ImGuiContext], sampler : vk.VkSampler) -> vk.VkDescriptorSet {
    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    frame :: scratch_arena()
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)

    descriptor_set : vk.VkDescriptorSet
    alloc_info := vk.VkDescriptorSetAllocateInfo.{
        descriptorPool = if cast[u64](bd.DescriptorPool) != 0 { bd.DescriptorPool } else { v.DescriptorPool },
        descriptorSetCount = 1,
        pSetLayouts = &bd.DescriptorSetLayoutSampler,
    }
    err :: vk.vkAllocateDescriptorSets(v.Device, &alloc_info, &descriptor_set)
    check_vk_result(g, err)

    desc_image :: memory.new_value(vk.VkDescriptorImageInfo.{sampler = sampler}, from_frame)
    sampler_write_desc := vk.VkWriteDescriptorSet.{
        dstSet = descriptor_set,
        descriptorCount = 1,
        dstBinding = 0,
        descriptorType = .VK_DESCRIPTOR_TYPE_SAMPLER,
        pImageInfo = desc_image,
    }
    no_copy := vk.VkCopyDescriptorSet.{}
    vk.vkUpdateDescriptorSets(v.Device, 1, &sampler_write_desc, 0, &no_copy)
    return descriptor_set
}

/**
 * Make what the backend draws with, each only if it isn't made yet: the descriptor set layouts, a descriptor pool of
 * InitInfo.DescriptorPoolSize (when it's above 0), the linear and nearest samplers and their descriptor sets, the
 * pipeline layout, the main pipeline when InitInfo says enough to make it (a RenderPass, or UseDynamicRendering with
 * a PipelineRenderingCreateInfo), and the command pool and buffer textures are uploaded with.
 *
 * @return true; upstream has no failure yet (a failed call goes to CheckVkResultFn).
 */
create_device_objects :: fn(g : ptr[mut imgui.ImGuiContext]) -> bool {
    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    err : vk.VkResult
    frame :: scratch_arena()
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)

    // Create descriptor set layouts and descriptor pool
    {
        if cast[u64](bd.DescriptorSetLayoutTexture) == 0 {
            create_descriptor_set_layout(g, &bd.DescriptorSetLayoutTexture, .VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE)
        }
        if cast[u64](bd.DescriptorSetLayoutSampler) == 0 {
            create_descriptor_set_layout(g, &bd.DescriptorSetLayoutSampler, .VK_DESCRIPTOR_TYPE_SAMPLER)
        }
    }
    if v.DescriptorPoolSize != 0 && cast[u64](bd.DescriptorPool) == 0 {
        assert(
            v.DescriptorPoolSize >= IMGUI_IMPL_VULKAN_MINIMUM_SAMPLED_IMAGE_POOL_SIZE,
            "imgui_impl_vulkan: DescriptorPoolSize is below IMGUI_IMPL_VULKAN_MINIMUM_SAMPLED_IMAGE_POOL_SIZE"
        )
        pool_sizes :: memory.new_value(
            vk.VkDescriptorPoolSize.[
                vk.VkDescriptorPoolSize.{
                    type = .VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE,
                    descriptorCount = v.DescriptorPoolSize,
                },
                vk.VkDescriptorPoolSize.{
                    type = .VK_DESCRIPTOR_TYPE_SAMPLER,
                    descriptorCount = IMGUI_IMPL_VULKAN_MINIMUM_SAMPLER_POOL_SIZE,
                }
            ],
            from_frame
        )
        pool_info := vk.VkDescriptorPoolCreateInfo.{
            flags = vk.VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT,
            maxSets = v.DescriptorPoolSize + IMGUI_IMPL_VULKAN_MINIMUM_SAMPLER_POOL_SIZE,
            poolSizeCount = cast[u32](pool_sizes.count),
            pPoolSizes = &pool_sizes[0],
        }
        err = vk.vkCreateDescriptorPool(v.Device, &pool_info, v.Allocator, &bd.DescriptorPool)
        check_vk_result(g, err)
    }

    // Create samplers (bilinear sampling is required)
    if !bd.SamplersCreated {
        info_linear := vk.VkSamplerCreateInfo.{
            magFilter = .VK_FILTER_LINEAR,
            minFilter = .VK_FILTER_LINEAR,
            mipmapMode = .VK_SAMPLER_MIPMAP_MODE_LINEAR,
            addressModeU = .VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
            addressModeV = .VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
            addressModeW = .VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
            minLod = -1000,
            maxLod = 1000,
            maxAnisotropy = 1.0,
        }

        info_nearest := info_linear
        info_nearest.magFilter = .VK_FILTER_NEAREST
        info_nearest.minFilter = .VK_FILTER_NEAREST
        info_nearest.mipmapMode = .VK_SAMPLER_MIPMAP_MODE_NEAREST

        {
            err = vk.vkCreateSampler(v.Device, &info_linear, v.Allocator, &bd.SamplerLinear)
            check_vk_result(g, err)
            bd.SamplerLinearDS = create_sampler_ds(g, bd.SamplerLinear)
            err = vk.vkCreateSampler(v.Device, &info_nearest, v.Allocator, &bd.SamplerNearest)
            check_vk_result(g, err)
            bd.SamplerNearestDS = create_sampler_ds(g, bd.SamplerNearest)
        }
        bd.SamplersCreated = true
    }

    if cast[u64](bd.PipelineLayout) == 0 {
        // Constants: we are using 'vec2 offset' and 'vec2 scale' instead of a full 3d projection matrix
        push_constants :: memory.new_value(
            vk.VkPushConstantRange.[
                vk.VkPushConstantRange.{
                    stageFlags = vk.VK_SHADER_STAGE_VERTEX_BIT,
                    offset = 0,
                    size = cast[u32](size_of(f32)) * 4,
                }
            ],
            from_frame
        )
        set_layout :: memory.new_value(
            vk.VkDescriptorSetLayout.[bd.DescriptorSetLayoutTexture, bd.DescriptorSetLayoutSampler],
            from_frame
        )
        layout_info := vk.VkPipelineLayoutCreateInfo.{
            setLayoutCount = 2,
            pSetLayouts = &set_layout[0],
            pushConstantRangeCount = 1,
            pPushConstantRanges = &push_constants[0],
        }
        err = vk.vkCreatePipelineLayout(v.Device, &layout_info, v.Allocator, &bd.PipelineLayout)
        check_vk_result(g, err)
    }

    // Create pipeline
    create_main := cast[u64](v.PipelineInfoMain.RenderPass) != 0
    create_main ||= v.UseDynamicRendering && v.PipelineInfoMain.PipelineRenderingCreateInfo is_some
    if create_main {
        create_main_pipeline(g, &v.PipelineInfoMain)
    }

    // Create command pool/buffer for texture upload
    if cast[u64](bd.TexCommandPool) == 0 {
        info := vk.VkCommandPoolCreateInfo.{flags = 0, queueFamilyIndex = v.QueueFamily}
        err = vk.vkCreateCommandPool(v.Device, &info, v.Allocator, &bd.TexCommandPool)
        check_vk_result(g, err)
    }
    if cast[rawptr](bd.TexCommandBuffer) == null {
        info := vk.VkCommandBufferAllocateInfo.{commandPool = bd.TexCommandPool, commandBufferCount = 1}
        err = vk.vkAllocateCommandBuffers(v.Device, &info, &bd.TexCommandBuffer)
        check_vk_result(g, err)
    }

    return true
}

/*
 * (Advanced) Use e.g. if you need to recreate pipeline without reinitializing the backend (see #8110, #8111)
 * The main window pipeline will be created by init() if possible (== RenderPass xor (UseDynamicRendering &&
 * PipelineRenderingCreateInfo is given))
 * Else, the pipeline can be created, or re-created, using create_main_pipeline() before rendering.
 */
/**
 * Make the main viewport's pipeline anew (destroying the one there was, which the GPU must be done with), for
 * pipeline_info_in, which becomes InitInfo.PipelineInfoMain; with dynamic rendering, its color attachment formats are
 * copied into the backend, so the caller's array needn't outlive the call.
 *
 * @param pipeline_info_in The pipeline's info, copied; it may be &InitInfo.PipelineInfoMain itself.
 */
create_main_pipeline :: fn(g : ptr[mut imgui.ImGuiContext], pipeline_info_in : ptr[PipelineInfo]) {
    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    if cast[u64](bd.Pipeline) != 0 {
        vk.vkDestroyPipeline(v.Device, bd.Pipeline, v.Allocator)
        bd.Pipeline = cast[vk.VkPipeline](0)
    }
    pipeline_info :: &v.PipelineInfoMain
    if cast[rawptr](pipeline_info) != cast[rawptr](pipeline_info_in) {
        // Upstream's assignment copies the ImVector; here the copy is a new array, and the backend's old one is freed
        old_dynamic_states := pipeline_info.ExtraDynamicStates
        pipeline_info^ = pipeline_info_in^
        pipeline_info.ExtraDynamicStates = copy_dynamic_states(pipeline_info_in.ExtraDynamicStates)
        runtime.array_free(&old_dynamic_states)
    }

    match pipeline_info.PipelineRenderingCreateInfo {
        case Some(pipeline_rendering_create_info) => {
            if v.UseDynamicRendering {
                match pipeline_rendering_create_info.pColorAttachmentFormats {
                    case Some(color_attachment_formats) => {
                        // Deep copy buffer to reduce error-rate for end user (#8282)
                        formats : vk.VkFormat[..]
                        runtime.array_copy(
                            view_of(
                                color_attachment_formats,
                                cast[usize](pipeline_rendering_create_info.colorAttachmentCount)
                            ),
                            &formats
                        )
                        runtime.array_free(&bd.PipelineRenderingCreateInfoColorAttachmentFormats)
                        bd.PipelineRenderingCreateInfoColorAttachmentFormats = formats
                        copied := pipeline_rendering_create_info
                        copied.pColorAttachmentFormats = if formats.count > 0 { &formats[0] } else { null }
                        pipeline_info.PipelineRenderingCreateInfo = copied
                    }
                    case None => {}
                }
            }
        }
        case None => {}
    }
    bd.Pipeline = create_pipeline(g, v.Device, v.Allocator, v.PipelineCache, pipeline_info)
}

/**
 * A copy of a pipeline's extra dynamic states for the backend to keep, where upstream's ImVector copies itself (the
 * port's own).
 *
 * @param states The states to copy; the caller keeps them.
 * @return A new array of the same states, empty for none; the backend's, freed by shutdown() or when replaced.
 */
copy_dynamic_states :: fn(states : vk.VkDynamicState[]) -> vk.VkDynamicState[..] {
    owned : vk.VkDynamicState[..]
    runtime.array_copy(states, &owned)
    return owned
}

/**
 * Destroy what create_device_objects() made, every viewport's render buffers, and the textures this context alone
 * uses (their ImTextureData marked destroyed). Waits for nothing: the caller has the device idle.
 * create_device_objects() can make them again.
 */
destroy_device_objects :: fn(g : ptr[mut imgui.ImGuiContext]) {
    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    h_destroy_all_viewports_render_buffers(g, v.Device, v.Allocator)

    // Destroy all textures
    for tex in imgui.get_platform_io(g).textures {
        if tex.ref_count == 1 {
            destroy_texture(g, tex)
        }
    }

    if bd.SamplersCreated {
        {
            // Free sampler descriptor sets from the user-provided pool. The internal pool is destroyed below.
            if cast[u64](bd.DescriptorPool) == 0 && cast[u64](bd.SamplerLinearDS) != 0 {
                _ = vk.vkFreeDescriptorSets(v.Device, v.DescriptorPool, 1, &bd.SamplerLinearDS)
            }
            if cast[u64](bd.DescriptorPool) == 0 && cast[u64](bd.SamplerNearestDS) != 0 {
                _ = vk.vkFreeDescriptorSets(v.Device, v.DescriptorPool, 1, &bd.SamplerNearestDS)
            }
            vk.vkDestroySampler(v.Device, bd.SamplerLinear, v.Allocator)
            vk.vkDestroySampler(v.Device, bd.SamplerNearest, v.Allocator)
            bd.SamplerLinearDS = cast[vk.VkDescriptorSet](0)
            bd.SamplerNearestDS = cast[vk.VkDescriptorSet](0)
            bd.SamplerLinear = cast[vk.VkSampler](0)
            bd.SamplerNearest = cast[vk.VkSampler](0)
        }
        bd.SamplersCreated = false
    }

    if cast[rawptr](bd.TexCommandBuffer) != null {
        vk.vkFreeCommandBuffers(v.Device, bd.TexCommandPool, 1, &bd.TexCommandBuffer)
        bd.TexCommandBuffer = cast[vk.VkCommandBuffer](null)
    }
    if cast[u64](bd.TexCommandPool) != 0 {
        vk.vkDestroyCommandPool(v.Device, bd.TexCommandPool, v.Allocator)
        bd.TexCommandPool = cast[vk.VkCommandPool](0)
    }
    if cast[u64](bd.ShaderModuleVert) != 0 {
        vk.vkDestroyShaderModule(v.Device, bd.ShaderModuleVert, v.Allocator)
        bd.ShaderModuleVert = cast[vk.VkShaderModule](0)
    }
    if cast[u64](bd.ShaderModuleFrag) != 0 {
        vk.vkDestroyShaderModule(v.Device, bd.ShaderModuleFrag, v.Allocator)
        bd.ShaderModuleFrag = cast[vk.VkShaderModule](0)
    }
    if cast[u64](bd.DescriptorSetLayoutTexture) != 0 {
        vk.vkDestroyDescriptorSetLayout(v.Device, bd.DescriptorSetLayoutTexture, v.Allocator)
        bd.DescriptorSetLayoutTexture = cast[vk.VkDescriptorSetLayout](0)
    }
    if cast[u64](bd.DescriptorSetLayoutSampler) != 0 {
        vk.vkDestroyDescriptorSetLayout(v.Device, bd.DescriptorSetLayoutSampler, v.Allocator)
        bd.DescriptorSetLayoutSampler = cast[vk.VkDescriptorSetLayout](0)
    }
    if cast[u64](bd.PipelineLayout) != 0 {
        vk.vkDestroyPipelineLayout(v.Device, bd.PipelineLayout, v.Allocator)
        bd.PipelineLayout = cast[vk.VkPipelineLayout](0)
    }
    if cast[u64](bd.Pipeline) != 0 {
        vk.vkDestroyPipeline(v.Device, bd.Pipeline, v.Allocator)
        bd.Pipeline = cast[vk.VkPipeline](0)
    }
    if cast[u64](bd.PipelineForViewports) != 0 {
        vk.vkDestroyPipeline(v.Device, bd.PipelineForViewports, v.Allocator)
        bd.PipelineForViewports = cast[vk.VkPipeline](0)
    }
    if cast[u64](bd.DescriptorPool) != 0 {
        vk.vkDestroyDescriptorPool(v.Device, bd.DescriptorPool, v.Allocator)
        bd.DescriptorPool = cast[vk.VkDescriptorPool](0)
    }
}

/**
 * A loader function over vkGetDeviceProcAddr, for load_functions().
 *
 * @param function_name The command's name, zero-terminated.
 * @param user_data The VkDevice to look the command up on.
 * @return The command, or None when the device doesn't have it.
 */
get_device_proc_addr :: fn(function_name : cstring, user_data : rawptr) -> vk.PFN_vkVoidFunction? {
    return bit_cast[vk.PFN_vkVoidFunction?](vk.vkGetDeviceProcAddr(cast[vk.VkDevice](user_data), function_name))
}

/**
 * Find vkCmdBeginRendering and vkCmdEndRendering through loader_func into functions: the core commands, or the KHR
 * pair when the core ones aren't both there; None for those it doesn't find.
 *
 * @param user_data Given to loader_func.
 */
load_dynamic_rendering_functions :: fn(
    functions : ptr[mut Functions],
    loader_func : (fn(function_name : cstring, user_data : rawptr) -> vk.PFN_vkVoidFunction?),
    user_data : rawptr
) {
    // Try the core commands first, then fall back to the KHR pair. (#5446, #8326, #8365, #8600)
    functions.pfn_vkCmdBeginRenderingKHR = bit_cast[vk.PFN_vkCmdBeginRenderingKHR?](loader_func(
        "vkCmdBeginRendering",
        user_data
    ))
    functions.pfn_vkCmdEndRenderingKHR = bit_cast[vk.PFN_vkCmdEndRenderingKHR?](loader_func(
        "vkCmdEndRendering",
        user_data
    ))
    if functions.pfn_vkCmdBeginRenderingKHR == null || functions.pfn_vkCmdEndRenderingKHR == null {
        functions.pfn_vkCmdBeginRenderingKHR = bit_cast[vk.PFN_vkCmdBeginRenderingKHR?](loader_func(
            "vkCmdBeginRenderingKHR",
            user_data
        ))
        functions.pfn_vkCmdEndRenderingKHR = bit_cast[vk.PFN_vkCmdEndRenderingKHR?](loader_func(
            "vkCmdEndRenderingKHR",
            user_data
        ))
    }
}

/*
 * If unspecified by user, assume that ApiVersion == HeaderVersion
 * We don't care about other versions than 1.3 for our checks, so don't need to make this exhaustive (e.g. with all
 * #ifdef VK_VERSION_1_X checks)
 */
/**
 * The API version InitInfo.ApiVersion of 0 stands for.
 *
 * @return VK_HEADER_VERSION_COMPLETE, vendor:vulkan's registry's version (1.3.268).
 */
get_default_api_version :: fn() -> u32 {
    return vk.VK_HEADER_VERSION_COMPLETE
}

/*
 * With a custom loader you can load functions before creating the device, e.g.:
 *   load_functions(&functions, VK_API_VERSION_1_3, VK_NULL_HANDLE, loader) where loader returns
 *   vkGetInstanceProcAddr(your_vk_instance, function_name).
 * But this would be roughly equivalent to not setting VK_NO_PROTOTYPES.
 */
/**
 * Load the Vulkan functions the backend finds by name (the dynamic rendering commands) into functions, for init().
 * Only needed to pick the loader: init() loads them through vkGetDeviceProcAddr itself when it isn't given any.
 *
 * @param functions Filled: the commands, None for those not found, and Device set to device.
 * @param api_version The instance's API version; 0 for VK_HEADER_VERSION_COMPLETE.
 * @param device The device they're for, which init()'s InitInfo.Device must then be; 0 (VK_NULL_HANDLE) if loaded
 *     before the device is made, with a loader_func.
 * @param loader_func Finds a command by name; None for vkGetDeviceProcAddr on device.
 * @param user_data Given to loader_func.
 * @return Whether there was a loader to load with: false (after an assert) with neither loader_func nor device.
 */
load_functions :: fn(
    functions : ptr[mut Functions],
    api_version : u32,
    // Hemera: #escaping, as a handle parameter is a local value and Functions keeps it (a handle loaded from the heap)
    device #escaping : vk.VkDevice,
    loader_func : (fn(function_name : cstring, user_data : rawptr) -> vk.PFN_vkVoidFunction?)?,
    user_data : rawptr = null
) -> bool {
    loader := loader_func
    loader_data := user_data
    if loader == null && cast[rawptr](device) != null {
        loader = get_device_proc_addr
        loader_data = cast[rawptr](device)
    }
    assert(loader != null, "imgui_impl_vulkan: load_functions needs a loader_func or a device")
    load :: loader or_return false
    // Upstream only reads the version for descriptor heap mode, which isn't ported
    version := api_version
    if version == 0 {
        version = get_default_api_version()
    }

    load_dynamic_rendering_functions(functions, load, loader_data)

    functions.Device = device
    return true
}

/**
 * Set the backend up for g: its data in io.backend_renderer_user_data, its name, its flags (RendererHasVtxOffset,
 * RendererHasTextures, RendererHasViewports), platform_io's draw callbacks, its device objects
 * (create_device_objects()), the main viewport's renderer data, and the renderer's viewport functions.
 *
 * @param info What the backend draws with, copied; its ApiVersion is set to get_default_api_version() when 0. Asserts
 *     on a device, queue or count missing, on both or neither of DescriptorPool and DescriptorPoolSize, and on a
 *     RenderPass with UseDynamicRendering.
 * @param functions What load_functions() loaded, copied, for info.Device (or loaded before any device); None for
 *     init() to find them through vkGetDeviceProcAddr when UseDynamicRendering needs them.
 * @return true; upstream's failures assert.
 */
init :: fn(g : ptr[mut imgui.ImGuiContext], info : ptr[mut InitInfo], functions : ptr[Functions]? = null) -> bool {
    io :: imgui.get_io(g)
    _ = imgui.debug_check_version_and_data_layout(
        imgui.DEAR_IMGUI_VERSION,
        size_of(imgui.ImGuiIO),
        size_of(imgui.ImGuiStyle),
        size_of(imgui.ImVec2),
        size_of(imgui.ImVec4),
        size_of(imgui.ImDrawVert),
        size_of(imgui.ImDrawIdx)
    )
    // Upstream asserts g_FunctionsLoaded too, which is always true without IMGUI_IMPL_VULKAN_USE_LOADER
    match functions {
        case Some(loaded) => {
            assert(
                cast[rawptr](loaded.Device) == null || loaded.Device == info.Device,
                "Call load_functions() again when switching devices!"
            )
        }
        case None => {}
    }
    assert(io.backend_renderer_user_data == null, "Already initialized a renderer backend!")

    if info.ApiVersion == 0 {
        info.ApiVersion = get_default_api_version()
    }

    // Setup backend capabilities flags
    bd :: new(Data)
    io.backend_renderer_user_data = cast[rawptr](bd)
    io.backend_renderer_name = "imgui_impl_vulkan"
    // We can honor the ImDrawCmd::VtxOffset field, allowing for large meshes.
    io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasVtxOffset
    // We can honor ImGuiPlatformIO::Textures[] requests during render.
    io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasTextures
    // We can create multi-viewports on the Renderer side (optional)
    io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasViewports

    platform_io :: imgui.get_platform_io(g)
    platform_io.draw_callback_reset_render_state = draw_callback_reset_render_state
    platform_io.draw_callback_set_sampler_linear = draw_callback_set_sampler_linear
    platform_io.draw_callback_set_sampler_nearest = draw_callback_set_sampler_nearest

    // Sanity checks
    assert(cast[rawptr](info.Instance) != null, "imgui_impl_vulkan: InitInfo.Instance isn't set")
    assert(cast[rawptr](info.PhysicalDevice) != null, "imgui_impl_vulkan: InitInfo.PhysicalDevice isn't set")
    assert(cast[rawptr](info.Device) != null, "imgui_impl_vulkan: InitInfo.Device isn't set")
    assert(cast[rawptr](info.Queue) != null, "imgui_impl_vulkan: InitInfo.Queue isn't set")
    assert(info.MinImageCount >= 2, "imgui_impl_vulkan: InitInfo.MinImageCount is below 2")
    assert(info.ImageCount >= info.MinImageCount, "imgui_impl_vulkan: InitInfo.ImageCount is below MinImageCount")
    if cast[u64](info.DescriptorPool) != 0 {
        // Either DescriptorPool or DescriptorPoolSize must be set, not both!
        assert(info.DescriptorPoolSize == 0, "Either DescriptorPool or DescriptorPoolSize must be set, not both!")
    }
    else {
        assert(info.DescriptorPoolSize > 0, "Either DescriptorPool or DescriptorPoolSize must be set, not both!")
    }
    if info.UseDynamicRendering {
        assert(
            cast[u64](info.PipelineInfoMain.RenderPass) == 0
                && cast[u64](info.PipelineInfoForViewports.RenderPass) == 0,
            "imgui_impl_vulkan: no RenderPass with UseDynamicRendering"
        )
    }

    bd.VulkanInitInfo = info^
    // Upstream's assignment copies the ImVectors; here the copies are new arrays, which shutdown() frees
    bd.VulkanInitInfo.PipelineInfoMain.ExtraDynamicStates = copy_dynamic_states(
        info.PipelineInfoMain.ExtraDynamicStates
    )
    bd.VulkanInitInfo.PipelineInfoForViewports.ExtraDynamicStates = copy_dynamic_states(
        info.PipelineInfoForViewports.ExtraDynamicStates
    )
    match functions {
        case Some(loaded) => bd.Functions = loaded^
        case None => {}
    }

    if info.UseDynamicRendering
        && (bd.Functions.pfn_vkCmdBeginRenderingKHR == null || bd.Functions.pfn_vkCmdEndRenderingKHR == null) {
        load_dynamic_rendering_functions(&bd.Functions, get_device_proc_addr, cast[rawptr](info.Device))
    }
    if info.UseDynamicRendering {
        assert(
            bd.Functions.pfn_vkCmdBeginRenderingKHR != null && bd.Functions.pfn_vkCmdEndRenderingKHR != null,
            "imgui_impl_vulkan: no vkCmdBeginRendering and vkCmdEndRendering for UseDynamicRendering"
        )
    }

    properties : vk.VkPhysicalDeviceProperties
    vk.vkGetPhysicalDeviceProperties(info.PhysicalDevice, &properties)
    bd.NonCoherentAtomSize = properties.limits.nonCoherentAtomSize

    if !create_device_objects(g) {
        assert(false, "create_device_objects() failed!") // <- Can't be hit yet.
    }

    /*
     * Our render function expects RendererUserData to be storing the window render buffer we need (for the main
     * viewport we won't use .Window)
     */
    main_viewport :: imgui.get_main_viewport(g)
    main_viewport.renderer_user_data = cast[rawptr](new(ViewportData))

    // Until imgui_impl_vulkan_viewports.hsc is ported
    if IMGUI_IMPL_VULKAN_VIEWPORTS_PORTED {
        init_multi_viewport_support(g)
    }

    return true
}

/**
 * Undo init(): destroy the device objects, every viewport's render buffers and the textures (destroy_device_objects()),
 * the main viewport's renderer data and the platform windows' (shutdown_multi_viewport_support()), clear io's
 * backend name, data and flags and platform_io's renderer handlers, and free the backend's data. Waits for nothing:
 * the caller has the device idle. Asserts when the backend isn't initialized.
 */
shutdown :: fn(g : ptr[mut imgui.ImGuiContext]) {
    bd :: get_backend_data(g) or_else compute[ptr[mut Data]] {
            assert(false, "No renderer backend to shutdown, or already shutdown?")
            intrinsics.trap()
        }
    io :: imgui.get_io(g)
    platform_io :: imgui.get_platform_io(g)

    // First destroy objects in all viewports
    destroy_device_objects(g)

    // Manually delete main viewport render data in case we haven't initialized for viewports
    main_viewport :: imgui.get_main_viewport(g)
    if main_viewport.renderer_user_data != null {
        vd :: cast[ptr[mut ViewportData]](main_viewport.renderer_user_data)
        free(vd)
    }
    main_viewport.renderer_user_data = null

    /*
     * Clean up windows
     * Until imgui_impl_vulkan_viewports.hsc is ported
     */
    if IMGUI_IMPL_VULKAN_VIEWPORTS_PORTED {
        shutdown_multi_viewport_support(g)
    }

    io.backend_renderer_name = ""
    io.backend_renderer_user_data = null
    io.backend_flags &= ~(imgui.ImGuiBackendFlags_RendererHasVtxOffset
        | imgui.ImGuiBackendFlags_RendererHasTextures
        | imgui.ImGuiBackendFlags_RendererHasViewports)
    imgui.platform_io_clear_renderer_handlers(platform_io)
    // Upstream's IM_DELETE runs the ImVectors' destructors
    runtime.array_free(&bd.PipelineRenderingCreateInfoColorAttachmentFormats)
    runtime.array_free(&bd.VulkanInitInfo.PipelineInfoMain.ExtraDynamicStates)
    runtime.array_free(&bd.VulkanInitInfo.PipelineInfoForViewports.ExtraDynamicStates)
    free(bd)
}

/** Check the backend is initialized, asserting when it isn't; nothing else, as upstream's. */
new_frame :: fn(g : ptr[mut imgui.ImGuiContext]) {
    bd :: get_backend_data(g)
    assert(bd != null, "Context or backend not initialized! Did you call imgui_impl_vulkan.init()?")
}

/**
 * To override MinImageCount after initialization (e.g. if swap chain is recreated). Unsupported, as upstream's
 * FIXME-VIEWPORT says: a count other than the current one asserts (every viewport's swap chain would need making
 * again); past the assert it waits for the device, destroys every viewport's render buffers and keeps the count.
 *
 * @param min_image_count The swap chain's minimum image count: 2 or more.
 */
set_min_image_count :: fn(g : ptr[mut imgui.ImGuiContext], min_image_count : u32) {
    bd :: backend_data_must(g)
    assert(min_image_count >= 2, "imgui_impl_vulkan: a min image count below 2")
    if bd.VulkanInitInfo.MinImageCount == min_image_count {
        return void
    }

    assert(false, "imgui_impl_vulkan: set_min_image_count can't change the count") // FIXME-VIEWPORT: Unsupported. Need to recreate all swap chains!
    v :: &bd.VulkanInitInfo
    err :: vk.vkDeviceWaitIdle(v.Device)
    check_vk_result(g, err)
    h_destroy_all_viewports_render_buffers(g, v.Device, v.Allocator)

    bd.VulkanInitInfo.MinImageCount = min_image_count
}

/*
 * Register a texture by creating a descriptor
 * FIXME: This is experimental in the sense that we are unsure how to best design/tackle this problem, please post to
 * https://github.com/ocornut/imgui/pull/914 if you have suggestions.
 */
/**
 * Register an image view as a texture: a descriptor set of DescriptorSetLayoutTexture's layout (set 0) holding it,
 * from the backend's pool (or InitInfo.DescriptorPool when it made none). Draw it with
 * imgui.ImTextureRef.{tex_id = cast[imgui.ImTextureID](set)}; give it to remove_texture() when done.
 *
 * @param image_view Sampled by the fragment shader; kept alive by the caller until remove_texture().
 * @param image_layout The layout the image is in whenever it's drawn, usually VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL.
 * @return The descriptor set; 0 when the pool is full, after CheckVkResultFn is given the error.
 */
add_texture :: fn(
    g : ptr[mut imgui.ImGuiContext],
    image_view : vk.VkImageView,
    image_layout : vk.VkImageLayout
) -> vk.VkDescriptorSet {
    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    pool :: if cast[u64](bd.DescriptorPool) != 0 { bd.DescriptorPool } else { v.DescriptorPool }
    frame :: scratch_arena()
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)

    // Create Descriptor Set:
    descriptor_set : vk.VkDescriptorSet
    {
        alloc_info := vk.VkDescriptorSetAllocateInfo.{
            descriptorPool = pool,
            descriptorSetCount = 1,
            pSetLayouts = &bd.DescriptorSetLayoutTexture,
        }
        err :: vk.vkAllocateDescriptorSets(v.Device, &alloc_info, &descriptor_set)
        check_vk_result(g, err)
    }

    // Update the Descriptor Set:
    if cast[u64](descriptor_set) != 0 {
        desc_image :: memory.new_value(
            vk.VkDescriptorImageInfo.[vk.VkDescriptorImageInfo.{imageView = image_view, imageLayout = image_layout}],
            from_frame
        )
        write_desc := vk.VkWriteDescriptorSet.[
            vk.VkWriteDescriptorSet.{
                dstSet = descriptor_set,
                descriptorCount = 1,
                descriptorType = .VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE,
                pImageInfo = &desc_image[0],
            }
        ]
        no_copy := vk.VkCopyDescriptorSet.{}
        vk.vkUpdateDescriptorSets(v.Device, 1, &write_desc[0], 0, &no_copy)
    }
    return descriptor_set
}

/**
 * Free a descriptor set add_texture() gave, back to the pool it came from. The GPU must be done with it.
 *
 * @param descriptor_set From add_texture().
 */
remove_texture :: fn(g : ptr[mut imgui.ImGuiContext], descriptor_set : vk.VkDescriptorSet) {
    bd :: backend_data_must(g)
    v :: &bd.VulkanInitInfo
    pool :: if cast[u64](bd.DescriptorPool) != 0 { bd.DescriptorPool } else { v.DescriptorPool }
    descriptor_set_copy := descriptor_set
    _ = vk.vkFreeDescriptorSets(v.Device, pool, 1, &descriptor_set_copy)
}

/**
 * Destroy a frame's vertex and index buffers and their memory, those that exist, and zero their handles and sizes.
 * Waits for nothing: the caller knows the GPU is done with them.
 *
 * @param allocator Vulkan's allocation callbacks they were made with, or None.
 */
destroy_frame_render_buffers :: fn(
    device : vk.VkDevice,
    buffers : ptr[mut FrameRenderBuffers],
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    if cast[u64](buffers.VertexBuffer) != 0 {
        vk.vkDestroyBuffer(device, buffers.VertexBuffer, allocator)
        buffers.VertexBuffer = cast[vk.VkBuffer](0)
    }
    if cast[u64](buffers.VertexBufferMemory) != 0 {
        vk.vkFreeMemory(device, buffers.VertexBufferMemory, allocator)
        buffers.VertexBufferMemory = cast[vk.VkDeviceMemory](0)
    }
    if cast[u64](buffers.IndexBuffer) != 0 {
        vk.vkDestroyBuffer(device, buffers.IndexBuffer, allocator)
        buffers.IndexBuffer = cast[vk.VkBuffer](0)
    }
    if cast[u64](buffers.IndexBufferMemory) != 0 {
        vk.vkFreeMemory(device, buffers.IndexBufferMemory, allocator)
        buffers.IndexBufferMemory = cast[vk.VkDeviceMemory](0)
    }
    buffers.VertexBufferSize = 0
    buffers.IndexBufferSize = 0
}

/**
 * Destroy each of a viewport's frames' buffers (destroy_frame_render_buffers()), free their array, and zero Index and
 * Count. Waits for nothing: the caller knows the GPU is done with them.
 *
 * @param allocator Vulkan's allocation callbacks they were made with, or None.
 */
destroy_window_render_buffers :: fn(
    device : vk.VkDevice,
    buffers : ptr[mut WindowRenderBuffers],
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    for n in cast[u32](0)..<buffers.Count {
        // Bounds: Count is the array's count, which the checks don't know of the two fields
        if cast[usize](n) < buffers.FrameRenderBuffers.count {
            destroy_frame_render_buffers(device, &buffers.FrameRenderBuffers[n], allocator)
        }
    }
    runtime.array_free(&buffers.FrameRenderBuffers)
    buffers.Index = 0
    buffers.Count = 0
}

/** imgui's not_ported, which ends the program saying what isn't ported. */
not_ported :: fn(upstream : string, location := #caller_location) #never_returns {
    imgui.not_ported(upstream, location)
}
