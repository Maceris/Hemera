/**
 * KDL 2.0 (https://kdl.dev), a document language of nodes with arguments, properties and children: parse reads text
 * into a Document that keeps where in the text each node, argument and property was, strictly, as the specification's
 * grammar has it; write_document writes one in the canonical form the KDL project's own tests expect.
 *
 *     match kdl.parse("window \"Settings\" width=640 {\n    button ok\n}") {
 *         case Ok(document) => {
 *             defer kdl.free_document(&document)
 *             window :: kdl.find_node(document.nodes, "window") or_return null
 *             title :: kdl.as_string(kdl.argument(window, 0) or_return null) or_return null
 *             width :: kdl.as_i64(kdl.property(window, "width") or_return null) or_return null
 *         }
 *         case Error(error) => {
 *             log_warn("line %, column %: %", error.position.line, error.position.column, kdl.describe(error.kind))
 *         }
 *     }
 *
 * It reads and writes nothing but memory, so it runs at compile time too, like over a #file_data.
 */
package kdl

import tiers from "std:tiers"

/** This package's tier: a parsed document and the writer's builder need an Allocator in context. */
PACKAGE_TIER :: tiers.Tier.Allocating
