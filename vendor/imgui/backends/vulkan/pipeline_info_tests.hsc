package imgui_impl_vulkan

import runtime from "base:runtime"
import memory from "std:memory"
import testing from "std:testing"
import vulkan as vk from "vendor:vulkan"

/*
 * Tests of what the backend keeps of the PipelineInfo it's given: its own copy of ExtraDynamicStates, as upstream's
 * ImVector assignment makes one, so the caller's array is the caller's to free.
 */

/**
 * create_main_pipeline() keeps a copy of ExtraDynamicStates, not the caller's array: the backend's PipelineInfoMain
 * has the state in memory of its own, the caller frees theirs, the pipeline is made again from the backend's info,
 * and shutdown frees the copy, with nothing the validation layer reports.
 */
vulkan_keeps_its_own_extra_dynamic_states #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    device :: open_test_device(t)?
    return end_test_device(t, device, own_extra_dynamic_states(t, device))
}

own_extra_dynamic_states :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice]) -> testing.Outcome {
    frame :: memory.make_arena() or_else {
        return testing.require(t, false, "memory for the arena")
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)
    ui :: open_vulkan_ui(t, device, 64, 64, VulkanUiOptions.{no_pipeline = true})?
    defer close_vulkan_ui(ui, device)
    bd :: get_backend_data(ui.g) or_return testing.require(t, false, "init set the backend's data")

    pipeline_info := pipeline_info_for(&ui.target, false, from_frame)
    runtime.array_add(&pipeline_info.ExtraDynamicStates, vk.VkDynamicState.VK_DYNAMIC_STATE_BLEND_CONSTANTS)
    create_main_pipeline(ui.g, &pipeline_info)
    kept :: bd.VulkanInitInfo.PipelineInfoMain.ExtraDynamicStates
    testing.require_eq(t, kept.count, cast[usize](1), "the backend's PipelineInfoMain has the extra state")?
    // Bounds: the count was required above, but the checks forget it across the call
    if kept.count == 1 && pipeline_info.ExtraDynamicStates.count == 1 {
        state :: kept[0]
        shared :: cast[rawptr](&kept[0]) == cast[rawptr](&pipeline_info.ExtraDynamicStates[0])
        testing.expect_eq(t, state, vk.VkDynamicState.VK_DYNAMIC_STATE_BLEND_CONSTANTS, "the state kept")
        testing.expect(t, !shared, "the backend's states aren't the caller's array")
    }
    runtime.array_free(&pipeline_info.ExtraDynamicStates)

    // Made again from the backend's own info, which would read the caller's freed array if it were kept
    create_main_pipeline(ui.g, &bd.VulkanInitInfo.PipelineInfoMain)
    return testing.require_ne(t, cast[u64](bd.Pipeline), cast[u64](0), "create_main_pipeline made it again")
}
