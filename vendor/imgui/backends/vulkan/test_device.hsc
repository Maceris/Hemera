package imgui_impl_vulkan

import runtime from "base:runtime"
import c_string from "std:c_string"
import memory from "std:memory"
import testing from "std:testing"
import vulkan as vk from "vendor:vulkan"

/*
 * A Vulkan device for the backend's tests, with no window: an instance with the validation layer when it's installed,
 * whose messages the test device keeps, the first physical device with a graphics queue, and an offscreen colour
 * target the tests draw into and read back.
 *
 * A machine without a Vulkan device skips the tests that need one. One without the loader (vulkan-1.dll,
 * libvulkan.so) can't run the test program at all, since the program links it.
 *
 * What the structs given to Vulkan point at comes from an arena: the struct itself can be a local, but what it points
 * to can't be (docs/memory.md, Pointers to the Stack).
 */

/** The offscreen target's format: 4 bytes a pixel, red, green, blue, alpha. */
TEST_TARGET_FORMAT :: vk.VkFormat.VK_FORMAT_R8G8B8A8_UNORM

/** How much of a validation message the test device keeps, in bytes. */
TEST_MESSAGE_BYTES :: 1024

/** The longest a validation message is read for its terminator, in bytes. */
TEST_MESSAGE_LIMIT :: 65536

/** A device for one test, from open_test_device, closed with close_test_device. */
TestDevice :: struct {
    instance : vk.VkInstance,
    /** Its debug messenger, when the validation layer and VK_EXT_debug_utils are there; 0 otherwise. */
    messenger : vk.VkDebugUtilsMessengerEXT,
    procs : vk.VulkanInstanceProcs,
    /** Whether VK_LAYER_KHRONOS_validation is on: without it, nothing checks the backend's calls. */
    validation : bool,
    physical_device : vk.VkPhysicalDevice,
    /** A queue family with graphics. */
    queue_family   : u32,
    device         : vk.VkDevice,
    queue          : vk.VkQueue,
    command_pool   : vk.VkCommandPool,
    command_buffer : vk.VkCommandBuffer,
    fence          : vk.VkFence,
    /** How many validation warnings and errors there were, which a test fails on. */
    message_count : u32,
    /** The first of them, up to TEST_MESSAGE_BYTES, for the failure's message. */
    first_message : u8[TEST_MESSAGE_BYTES],
    first_message_count #at_most(first_message.count) : usize,
}

/** An offscreen colour image a test draws into, and a host-visible buffer it's copied into to be read. */
TestTarget :: struct {
    width        : u32,
    height       : u32,
    image        : vk.VkImage,
    image_memory : vk.VkDeviceMemory,
    view         : vk.VkImageView,
    /** A render pass that clears the image and leaves it ready to copy from. */
    render_pass     : vk.VkRenderPass,
    framebuffer     : vk.VkFramebuffer,
    readback        : vk.VkBuffer,
    readback_memory : vk.VkDeviceMemory,
}

/**
 * The validation layer's callback: count the warnings and errors, and keep the first's text.
 *
 * @param user_data The TestDevice.
 */
test_device_message #calling_convention(.c) :: fn(
    severity : vk.VkDebugUtilsMessageSeverityFlagBitsEXT,
    types : vk.VkDebugUtilsMessageTypeFlagsEXT,
    data : ptr[vk.VkDebugUtilsMessengerCallbackDataEXT]?,
    user_data : rawptr
) -> vk.VkBool32 {
    device :: cast[ptr[mut TestDevice]](user_data)
    device.message_count += 1
    if device.message_count > 1 {
        return false
    }
    callback_data :: data or_return false
    message :: callback_data.pMessage or_return false
    text :: c_string.to_string(message, TEST_MESSAGE_LIMIT) or_else "(a message too long to read)"
    count : usize = 0
    for character in text {
        if count >= device.first_message.count {
            break
        }
        device.first_message[count] = cast[u8](character)
        count += 1
    }
    device.first_message_count = count
    return false
}

/** The first validation message, or "" before there's one. */
test_device_first_message :: fn(device : ptr[TestDevice]) -> string {
    return string_of(&device.first_message[0], device.first_message_count)
}

/** Fail a test, naming the call, unless result is VK_SUCCESS. */
require_vk :: fn(
    t : ptr[mut testing.T],
    result : vk.VkResult,
    call : string,
    location := #caller_location
) -> testing.Outcome {
    if result != .VK_SUCCESS {
        testing.note(t, "% gave %", call, result)
        testing.fail(t, call, location)
        return .Error(.Failed)
    }
    return .Ok
}

/** A fixed-size C string field's text, up to its terminator. */
field_text :: fn(field : ptr[u8[256]]) -> string {
    for byte, i in field^ {
        if byte == 0 {
            return string_of(&field[0], cast[usize](i))
        }
    }
    return string_of(&field[0], 256)
}

/** Whether the loader has an instance layer of that name. */
has_instance_layer :: fn(name : string) -> bool {
    count : u32 = 0
    if vk.vkEnumerateInstanceLayerProperties(&count, null) != .VK_SUCCESS || count == 0 {
        return false
    }
    layers, error :: runtime.new_array(vk.VkLayerProperties, cast[usize](count))
    defer runtime.free_array(layers)
    if error is_some || layers.count == 0 {
        return false
    }
    _ = vk.vkEnumerateInstanceLayerProperties(&count, &layers[0])
    for &layer in layers {
        if field_text(&layer.layerName) == name {
            return true
        }
    }
    return false
}

/**
 * Open a device for a test, or skip the test when there's none.
 *
 * @param t The test, skipped when the machine has no Vulkan device with graphics, and failed when making one fails.
 * @return The device, on the heap, for close_test_device; Error(Skipped) or Error(Failed) as above.
 */
open_test_device :: fn(t : ptr[mut testing.T]) -> Result[ptr[mut TestDevice], testing.Stopped] {
    frame :: memory.make_arena() or_else {
        testing.fail(t, "no memory for the arena")
        return .Error(.Failed)
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)
    device :: new(TestDevice)

    // The instance: Vulkan 1.3, with the validation layer and debug utils when they're there
    device.validation = has_instance_layer("VK_LAYER_KHRONOS_validation")
    application :: memory.new_value(vk.VkApplicationInfo.{apiVersion = vk.VK_API_VERSION_1_3}, from_frame)
    layers :: memory.new_value(cstring.["VK_LAYER_KHRONOS_validation"], from_frame)
    extensions :: memory.new_value(cstring.[vk.VK_EXT_DEBUG_UTILS_EXTENSION_NAME], from_frame)
    create := vk.VkInstanceCreateInfo.{pApplicationInfo = application}
    if device.validation {
        create.enabledLayerCount = 1
        create.ppEnabledLayerNames = &layers[0]
        create.enabledExtensionCount = 1
        create.ppEnabledExtensionNames = &extensions[0]
    }
    if vk.vkCreateInstance(&create, null, &device.instance) != .VK_SUCCESS {
        free(device)
        _ = testing.skip(t, "no Vulkan instance")
        return .Error(.Skipped)
    }
    vk.load_instance_procs(device.instance, &device.procs)
    if device.validation {
        match device.procs.vkCreateDebugUtilsMessengerEXT {
            case Some(create_messenger) => {
                messenger_info := vk.VkDebugUtilsMessengerCreateInfoEXT.{
                    messageSeverity = vk.VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT
                        | vk.VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT,
                    messageType = vk.VK_DEBUG_UTILS_MESSAGE_TYPE_GENERAL_BIT_EXT
                        | vk.VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT,
                    pfnUserCallback = test_device_message,
                    pUserData = device,
                }
                _ = create_messenger(device.instance, &messenger_info, null, &device.messenger)
            }
            case None => {}
        }
    }

    // The first physical device with a graphics queue
    count : u32 = 0
    _ = vk.vkEnumeratePhysicalDevices(device.instance, &count, null)
    found := false
    physical_devices, _ :: runtime.new_array(vk.VkPhysicalDevice, cast[usize](count))
    defer runtime.free_array(physical_devices)
    if physical_devices.count > 0 {
        _ = vk.vkEnumeratePhysicalDevices(device.instance, &count, &physical_devices[0])
    }
    for physical_device in physical_devices {
        match graphics_queue_family(physical_device) {
            case Some(family) => {
                device.physical_device = physical_device
                device.queue_family = family
                found = true
                break
            }
            case None => {}
        }
    }
    if !found {
        close_test_device(device)
        _ = testing.skip(t, "no Vulkan device with a graphics queue")
        return .Error(.Skipped)
    }

    // The device, its queue, and a command buffer and fence for the test's submissions
    priority :: memory.new_value(cast[f32](1), from_frame)
    queue_info :: memory.new_value(
        vk.VkDeviceQueueCreateInfo.{
            queueFamilyIndex = device.queue_family,
            queueCount = 1,
            pQueuePriorities = priority,
        },
        from_frame
    )
    device_info := vk.VkDeviceCreateInfo.{queueCreateInfoCount = 1, pQueueCreateInfos = queue_info}
    created :: vk.vkCreateDevice(device.physical_device, &device_info, null, &device.device)
    if created != .VK_SUCCESS {
        close_test_device(device)
        _ = require_vk(t, created, "vkCreateDevice")
        return .Error(.Failed)
    }
    vk.vkGetDeviceQueue(device.device, device.queue_family, 0, &device.queue)
    pool_info := vk.VkCommandPoolCreateInfo.{
        flags = vk.VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
        queueFamilyIndex = device.queue_family,
    }
    _ = vk.vkCreateCommandPool(device.device, &pool_info, null, &device.command_pool)
    allocate_info := vk.VkCommandBufferAllocateInfo.{
        commandPool = device.command_pool,
        level = .VK_COMMAND_BUFFER_LEVEL_PRIMARY,
        commandBufferCount = 1,
    }
    _ = vk.vkAllocateCommandBuffers(device.device, &allocate_info, &device.command_buffer)
    fence_info := vk.VkFenceCreateInfo.{}
    _ = vk.vkCreateFence(device.device, &fence_info, null, &device.fence)
    return .Ok(device)
}

/** The index of a physical device's first queue family with graphics, or None. */
graphics_queue_family :: fn(physical_device : vk.VkPhysicalDevice) -> u32? {
    count : u32 = 0
    vk.vkGetPhysicalDeviceQueueFamilyProperties(physical_device, &count, null)
    families, _ :: runtime.new_array(vk.VkQueueFamilyProperties, cast[usize](count))
    defer runtime.free_array(families)
    if families.count == 0 {
        return null
    }
    vk.vkGetPhysicalDeviceQueueFamilyProperties(physical_device, &count, &families[0])
    for family, i in families {
        if family.queueFlags & vk.VK_QUEUE_GRAPHICS_BIT != 0 {
            return cast[u32](i)
        }
    }
    return null
}

/**
 * Close a test device: wait for it, destroy what open_test_device made, and free it. What the test made on it must be
 * destroyed first, or the validation layer reports it.
 */
close_test_device :: fn(device : ptr[mut TestDevice]) {
    if cast[rawptr](device.device) != null {
        _ = vk.vkDeviceWaitIdle(device.device)
        vk.vkDestroyFence(device.device, device.fence, null)
        vk.vkDestroyCommandPool(device.device, device.command_pool, null)
        vk.vkDestroyDevice(device.device, null)
    }
    if cast[u64](device.messenger) != 0 {
        match device.procs.vkDestroyDebugUtilsMessengerEXT {
            case Some(destroy_messenger) => destroy_messenger(device.instance, device.messenger, null)
            case None => {}
        }
    }
    if cast[rawptr](device.instance) != null {
        vk.vkDestroyInstance(device.instance, null)
    }
    free(device)
}

/**
 * Fail a test if the validation layer reported anything, with the first message.
 *
 * @return Error(Failed) when it did.
 */
require_validation_clean :: fn(
    t : ptr[mut testing.T],
    device : ptr[TestDevice],
    location := #caller_location
) -> testing.Outcome {
    if device.message_count > 0 {
        testing.note(t, "% messages; the first: %", device.message_count, test_device_first_message(device))
        testing.fail(t, "the validation layer reported problems", location)
        return .Error(.Failed)
    }
    return .Ok
}

/** The index of a memory type with all of properties among type_bits, or None. */
test_memory_type :: fn(device : ptr[TestDevice], properties : vk.VkMemoryPropertyFlags, type_bits : u32) -> u32? {
    memory_properties : vk.VkPhysicalDeviceMemoryProperties
    vk.vkGetPhysicalDeviceMemoryProperties(device.physical_device, &memory_properties)
    for memory_type, i in memory_properties.memoryTypes {
        if cast[u32](i) >= memory_properties.memoryTypeCount {
            break
        }
        if memory_type.propertyFlags & properties == properties && type_bits & (cast[u32](1) << cast[u32](i)) != 0 {
            return cast[u32](i)
        }
    }
    return null
}

/**
 * Make an offscreen target of a size on a test device: its image, view, a render pass that clears it to be copied
 * from, a framebuffer, and a buffer to read it back through.
 *
 * @return The target, for destroy_test_target; Error(Failed) when the device can't.
 */
create_test_target :: fn(
    t : ptr[mut testing.T],
    device : ptr[TestDevice],
    width : u32,
    height : u32
) -> Result[TestTarget, testing.Stopped] {
    frame :: memory.make_arena() or_else {
        testing.fail(t, "no memory for the arena")
        return .Error(.Failed)
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)

    target := TestTarget.{width = width, height = height}
    image_info := vk.VkImageCreateInfo.{
        imageType = .VK_IMAGE_TYPE_2D,
        format = TEST_TARGET_FORMAT,
        extent = vk.VkExtent3D.{width = width, height = height, depth = 1},
        mipLevels = 1,
        arrayLayers = 1,
        samples = vk.VK_SAMPLE_COUNT_1_BIT,
        tiling = .VK_IMAGE_TILING_OPTIMAL,
        usage = vk.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | vk.VK_IMAGE_USAGE_TRANSFER_SRC_BIT,
        sharingMode = .VK_SHARING_MODE_EXCLUSIVE,
        initialLayout = .VK_IMAGE_LAYOUT_UNDEFINED,
    }
    require_vk(t, vk.vkCreateImage(device.device, &image_info, null, &target.image), "vkCreateImage")?
    image_requirements : vk.VkMemoryRequirements
    vk.vkGetImageMemoryRequirements(device.device, target.image, &image_requirements)
    image_type :: test_memory_type(device, vk.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, image_requirements.memoryTypeBits)
        or_else 0
    image_allocate := vk.VkMemoryAllocateInfo.{allocationSize = image_requirements.size, memoryTypeIndex = image_type}
    require_vk(t, vk.vkAllocateMemory(device.device, &image_allocate, null, &target.image_memory), "vkAllocateMemory")?
    require_vk(t, vk.vkBindImageMemory(device.device, target.image, target.image_memory, 0), "vkBindImageMemory")?

    view_info := vk.VkImageViewCreateInfo.{
        image = target.image,
        viewType = .VK_IMAGE_VIEW_TYPE_2D,
        format = TEST_TARGET_FORMAT,
        subresourceRange = vk.VkImageSubresourceRange.{
            aspectMask = vk.VK_IMAGE_ASPECT_COLOR_BIT,
            levelCount = 1,
            layerCount = 1,
        },
    }
    require_vk(t, vk.vkCreateImageView(device.device, &view_info, null, &target.view), "vkCreateImageView")?

    attachment :: memory.new_value(
        vk.VkAttachmentDescription.{
            format = TEST_TARGET_FORMAT,
            samples = vk.VK_SAMPLE_COUNT_1_BIT,
            loadOp = .VK_ATTACHMENT_LOAD_OP_CLEAR,
            storeOp = .VK_ATTACHMENT_STORE_OP_STORE,
            stencilLoadOp = .VK_ATTACHMENT_LOAD_OP_DONT_CARE,
            stencilStoreOp = .VK_ATTACHMENT_STORE_OP_DONT_CARE,
            initialLayout = .VK_IMAGE_LAYOUT_UNDEFINED,
            finalLayout = .VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
        },
        from_frame
    )
    color_reference :: memory.new_value(
        vk.VkAttachmentReference.{attachment = 0, layout = .VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL},
        from_frame
    )
    subpass :: memory.new_value(
        vk.VkSubpassDescription.{
            pipelineBindPoint = .VK_PIPELINE_BIND_POINT_GRAPHICS,
            colorAttachmentCount = 1,
            pColorAttachments = color_reference,
        },
        from_frame
    )
    // The copy after the pass waits for its colour writes
    dependency :: memory.new_value(
        vk.VkSubpassDependency.{
            srcSubpass = 0,
            dstSubpass = vk.VK_SUBPASS_EXTERNAL,
            srcStageMask = vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
            dstStageMask = vk.VK_PIPELINE_STAGE_TRANSFER_BIT,
            srcAccessMask = vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
            dstAccessMask = vk.VK_ACCESS_TRANSFER_READ_BIT,
        },
        from_frame
    )
    pass_info := vk.VkRenderPassCreateInfo.{
        attachmentCount = 1,
        pAttachments = attachment,
        subpassCount = 1,
        pSubpasses = subpass,
        dependencyCount = 1,
        pDependencies = dependency,
    }
    require_vk(t, vk.vkCreateRenderPass(device.device, &pass_info, null, &target.render_pass), "vkCreateRenderPass")?

    framebuffer_info := vk.VkFramebufferCreateInfo.{
        renderPass = target.render_pass,
        attachmentCount = 1,
        pAttachments = memory.new_value(target.view, from_frame),
        width = width,
        height = height,
        layers = 1,
    }
    require_vk(
        t,
        vk.vkCreateFramebuffer(device.device, &framebuffer_info, null, &target.framebuffer),
        "vkCreateFramebuffer"
    )?

    buffer_info := vk.VkBufferCreateInfo.{
        size = cast[vk.VkDeviceSize](cast[u64](width) * cast[u64](height) * 4),
        usage = vk.VK_BUFFER_USAGE_TRANSFER_DST_BIT,
        sharingMode = .VK_SHARING_MODE_EXCLUSIVE,
    }
    require_vk(t, vk.vkCreateBuffer(device.device, &buffer_info, null, &target.readback), "vkCreateBuffer")?
    buffer_requirements : vk.VkMemoryRequirements
    vk.vkGetBufferMemoryRequirements(device.device, target.readback, &buffer_requirements)
    buffer_type :: test_memory_type(
        device,
        vk.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | vk.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
        buffer_requirements.memoryTypeBits
    )
        or_else 0
    buffer_allocate := vk.VkMemoryAllocateInfo.{
        allocationSize = buffer_requirements.size,
        memoryTypeIndex = buffer_type,
    }
    require_vk(
        t,
        vk.vkAllocateMemory(device.device, &buffer_allocate, null, &target.readback_memory),
        "vkAllocateMemory"
    )?
    require_vk(
        t,
        vk.vkBindBufferMemory(device.device, target.readback, target.readback_memory, 0),
        "vkBindBufferMemory"
    )?
    return .Ok(target)
}

/** Destroy what create_test_target made. */
destroy_test_target :: fn(device : ptr[TestDevice], target : ptr[mut TestTarget]) {
    _ = vk.vkDeviceWaitIdle(device.device)
    vk.vkDestroyBuffer(device.device, target.readback, null)
    vk.vkFreeMemory(device.device, target.readback_memory, null)
    vk.vkDestroyFramebuffer(device.device, target.framebuffer, null)
    vk.vkDestroyRenderPass(device.device, target.render_pass, null)
    vk.vkDestroyImageView(device.device, target.view, null)
    vk.vkDestroyImage(device.device, target.image, null)
    vk.vkFreeMemory(device.device, target.image_memory, null)
}

/**
 * Record a frame into the target and read it back: the render pass, cleared to clear (red, green, blue, alpha, each
 * 0 to 1), with what draw records inside it, then the image copied to the readback buffer; submitted, and waited for.
 *
 * @param draw Records the frame's draws into the command buffer, inside the pass; null for a clear alone.
 * @param user_data Given to draw.
 * @return The pixels, width × height × 4 bytes, red first, top row first, in a new array the caller gives to
 *     runtime.free_array; Error(Failed) when a call fails.
 */
render_test_frame :: fn(
    t : ptr[mut testing.T],
    device : ptr[mut TestDevice],
    target : ptr[TestTarget],
    clear : f32[4],
    draw : (fn(command_buffer : vk.VkCommandBuffer, user_data : rawptr))?,
    user_data : rawptr = null
) -> Result[u8[], testing.Stopped] {
    frame :: memory.make_arena() or_else {
        testing.fail(t, "no memory for the arena")
        return .Error(.Failed)
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)

    command_buffer :: device.command_buffer
    require_vk(t, vk.vkResetCommandBuffer(command_buffer, 0), "vkResetCommandBuffer")?
    begin_info := vk.VkCommandBufferBeginInfo.{flags = vk.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT}
    require_vk(t, vk.vkBeginCommandBuffer(command_buffer, &begin_info), "vkBeginCommandBuffer")?

    clear_value :: memory.new_value(vk.VkClearValue.{color = vk.VkClearColorValue.{float32 = clear}}, from_frame)
    pass_begin := vk.VkRenderPassBeginInfo.{
        renderPass = target.render_pass,
        framebuffer = target.framebuffer,
        renderArea = vk.VkRect2D.{extent = vk.VkExtent2D.{width = target.width, height = target.height}},
        clearValueCount = 1,
        pClearValues = clear_value,
    }
    vk.vkCmdBeginRenderPass(command_buffer, &pass_begin, .VK_SUBPASS_CONTENTS_INLINE)
    match draw {
        case Some(record) => record(command_buffer, user_data)
        case None => {}
    }
    vk.vkCmdEndRenderPass(command_buffer)

    region := vk.VkBufferImageCopy.{
        imageSubresource = vk.VkImageSubresourceLayers.{aspectMask = vk.VK_IMAGE_ASPECT_COLOR_BIT, layerCount = 1},
        imageExtent = vk.VkExtent3D.{width = target.width, height = target.height, depth = 1},
    }
    vk.vkCmdCopyImageToBuffer(
        command_buffer,
        target.image,
        .VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
        target.readback,
        1,
        &region
    )
    // The host reads the buffer once the copy's done
    barrier := vk.VkBufferMemoryBarrier.{
        srcAccessMask = vk.VK_ACCESS_TRANSFER_WRITE_BIT,
        dstAccessMask = vk.VK_ACCESS_HOST_READ_BIT,
        srcQueueFamilyIndex = vk.VK_QUEUE_FAMILY_IGNORED,
        dstQueueFamilyIndex = vk.VK_QUEUE_FAMILY_IGNORED,
        buffer = target.readback,
        size = cast[vk.VkDeviceSize](vk.VK_WHOLE_SIZE),
    }
    // The bindings take every array as a pointer, so the empty ones still point at something
    no_memory_barrier := vk.VkMemoryBarrier.{}
    no_image_barrier := vk.VkImageMemoryBarrier.{}
    vk.vkCmdPipelineBarrier(
        command_buffer,
        vk.VK_PIPELINE_STAGE_TRANSFER_BIT,
        vk.VK_PIPELINE_STAGE_HOST_BIT,
        0,
        0,
        &no_memory_barrier,
        1,
        &barrier,
        0,
        &no_image_barrier
    )
    require_vk(t, vk.vkEndCommandBuffer(command_buffer), "vkEndCommandBuffer")?

    submit := vk.VkSubmitInfo.{commandBufferCount = 1, pCommandBuffers = memory.new_value(command_buffer, from_frame)}
    require_vk(t, vk.vkResetFences(device.device, 1, &device.fence), "vkResetFences")?
    require_vk(t, vk.vkQueueSubmit(device.queue, 1, &submit, device.fence), "vkQueueSubmit")?
    require_vk(t, vk.vkWaitForFences(device.device, 1, &device.fence, true, 10_000_000_000), "vkWaitForFences")?

    size :: cast[usize](target.width) * cast[usize](target.height) * 4
    mapped : rawptr = null
    require_vk(
        t,
        vk.vkMapMemory(device.device, target.readback_memory, 0, cast[vk.VkDeviceSize](vk.VK_WHOLE_SIZE), 0, &mapped),
        "vkMapMemory"
    )?
    pixels, _ :: runtime.new_array(u8, size)
    for byte, i in view_of(cast[ptr[u8]](mapped), pixels.count) {
        pixels[i] = byte
    }
    vk.vkUnmapMemory(device.device, target.readback_memory)
    return .Ok(pixels)
}

/** The test device works: a target cleared to a colour reads back as it, with nothing for the validation layer. */
test_device_clears_and_reads_back #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    device :: open_test_device(t)?
    defer close_test_device(device)
    target := create_test_target(t, device, 16, 8)?
    defer destroy_test_target(device, &target)

    pixels :: render_test_frame(t, device, &target, f32.[1, 0.5, 0, 1], null)?
    defer runtime.free_array(pixels)
    testing.require_eq(t, pixels.count, cast[usize](16 * 8 * 4), "a pixel's 4 bytes for each")?
    for pixel in 0..<(pixels.count / 4) {
        at :: pixel * 4
        if at + 3 >= pixels.count {
            break
        }
        red, green, blue, alpha :: pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3]
        // 0.5 is 127.5, which rounds either way
        if red != 255 || (green != 127 && green != 128) || blue != 0 || alpha != 255 {
            testing.note(t, "pixel % is % % % %", pixel, red, green, blue, alpha)
            testing.fail(t, "a pixel isn't the clear colour")
            break
        }
    }
    return require_validation_clean(t, device)
}

/**
 * The validation layer is listening, where it's installed: an invalid call, a buffer of no bytes, is reported, so a
 * test that finds nothing reported was checked.
 */
test_device_hears_the_validation_layer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    device :: open_test_device(t)?
    defer close_test_device(device)
    if !device.validation {
        return testing.skip(t, "VK_LAYER_KHRONOS_validation isn't installed")
    }
    buffer_info := vk.VkBufferCreateInfo.{
        size = 0,
        usage = vk.VK_BUFFER_USAGE_TRANSFER_DST_BIT,
        sharingMode = .VK_SHARING_MODE_EXCLUSIVE,
    }
    buffer : vk.VkBuffer
    _ = vk.vkCreateBuffer(device.device, &buffer_info, null, &buffer)
    if cast[u64](buffer) != 0 {
        vk.vkDestroyBuffer(device.device, buffer, null)
    }
    return testing.require(t, device.message_count > 0, "a buffer of no bytes is reported")
}
