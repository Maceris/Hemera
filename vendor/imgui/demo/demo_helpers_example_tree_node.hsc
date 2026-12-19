package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Helpers: ExampleTreeNode, ExampleMemberInfo (for use by Property Editor & Multi-Select
 * demos).
 */

/** Whether all of this section is ported. */
DEMO_HELPERS_EXAMPLE_TREE_NODE_PORTED :: true

// [SECTION] Helpers: ExampleTreeNode, ExampleMemberInfo (for use by Property Editor & Multi-Select demos)

/*
 * Simple representation for a tree
 * (this is designed to be simple to understand for our demos, not to be fancy or efficient etc.)
 */
ExampleTreeNode :: struct {
    // Tree structure
    /** Its name, a C string: the text up to the first zero. */
    name : u8[28],
    uid : i32,
    parent : ptr[mut ExampleTreeNode]?,
    /** Its children, each on the heap, its own. */
    childs : ptr[mut ExampleTreeNode][..],
    /** Maintaining this allows us to implement linear traversal more easily */
    index_in_parent : i32,

    // Leaf Data
    /** All leaves have data */
    has_data     : bool,
    data_my_bool : bool         = true,
    data_my_int  : i32          = 128,
    data_my_vec2 : imgui.ImVec2 = f32.[0.0, 3.141592],
}

/*
 * Simple representation of struct metadata/serialization data.
 * (this is a minimal version of what a typical advanced application may provide)
 */
ExampleMemberInfo :: struct {
    /** Member name */
    name : string,
    /** Member type */
    data_type : imgui.ImGuiDataType,
    /** Member count (1 when scalar) */
    data_count : i32,
    /** Offset inside parent structure */
    offset : i32,
}

/** Metadata description of ExampleTreeNode struct. */
ExampleTreeNodeMemberInfos :: ExampleMemberInfo.[
    ExampleMemberInfo.{"MyName", .String, 1, cast[i32](offset_of(ExampleTreeNode, name))},
    ExampleMemberInfo.{"MyBool", .Bool, 1, cast[i32](offset_of(ExampleTreeNode, data_my_bool))},
    ExampleMemberInfo.{"MyInt", .S32, 1, cast[i32](offset_of(ExampleTreeNode, data_my_int))},
    ExampleMemberInfo.{"MyVec2", .Float, 2, cast[i32](offset_of(ExampleTreeNode, data_my_vec2))}
]

/** A node on the heap, `name` cut to fit, added to `parent`'s children when there's one; freed with its tree. */
example_tree_create_node :: fn(
    name : string,
    uid : i32,
    parent #escaping : ptr[mut ExampleTreeNode]?
) -> ptr[mut ExampleTreeNode] {
    node :: new(ExampleTreeNode)
    _ = format_to_buffer(node.name[..], "%", name)
    node.uid = uid
    node.parent = parent
    match parent {
        case Some(p) => {
            node.index_in_parent = cast[i32](p.childs.count)
            array_add(&p.childs, node)
        }
        case None => node.index_in_parent = 0
    }
    return node
}

/** Frees a node and its children. */
example_tree_destroy_node :: fn(node : ptr[mut ExampleTreeNode]) {
    for child_node in node.childs {
        example_tree_destroy_node(child_node)
    }
    array_free(&node.childs)
    free(node)
}

/*
 * Create example tree data
 * (warning: this can allocates MANY MANY more times than other code in all of Dear ImGui + demo combined)
 * (a real application managing one million nodes would likely store its tree data differently)
 */
example_tree_create_demo_tree :: fn() -> ptr[mut ExampleTreeNode] {
    /*
     *     20 root nodes ->    211 total nodes,   ~261 allocs.
     *   1000 root nodes ->   ~11K total nodes,   ~14K allocs.
     *  10000 root nodes ->  ~123K total nodes,  ~154K allocs.
     * 100000 root nodes -> ~1338K total nodes, ~1666K allocs.
     */
    ROOT_ITEMS_COUNT : usize : 20

    category_names :: string.[
        "Apple",
        "Banana",
        "Cherry",
        "Kiwi",
        "Mango",
        "Orange",
        "Pear",
        "Pineapple",
        "Strawberry",
        "Watermelon"
    ]
    category_count :: category_names.count
    name_buf : u8[28]
    uid : i32 = 0
    uid += 1
    node_l0 :: example_tree_create_node("<ROOT>", uid, null)
    for idx_l0 in 0..<ROOT_ITEMS_COUNT {
        // Bounds: ROOT_ITEMS_COUNT is a multiple of category_count, so it's always one of them
        category :: min(idx_l0 / (ROOT_ITEMS_COUNT / category_count), category_count - 1)
        name :: format_to_buffer(
            name_buf[..],
            "% %",
            category_names[category],
            idx_l0 % (ROOT_ITEMS_COUNT / category_count)
        )
        uid += 1
        node_l1 :: example_tree_create_node(name, uid, node_l0)
        number_of_childs :: imgui.text_before_zero(node_l1.name[..]).count
        for idx_l1 in 0..<number_of_childs {
            child_name :: format_to_buffer(name_buf[..], "Child %", idx_l1)
            uid += 1
            node_l2 :: example_tree_create_node(child_name, uid, node_l1)
            node_l2.has_data = true
            if idx_l1 == 0 {
                sub_name :: format_to_buffer(name_buf[..], "Sub-child %", 0)
                uid += 1
                node_l3 :: example_tree_create_node(sub_name, uid, node_l2)
                node_l3.has_data = true
            }
        }
    }
    return node_l0
}
