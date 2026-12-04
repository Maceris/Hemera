/**
 * JSON (RFC 8259): parse reads text into a tree of Values, strictly, as the RFC's grammar has it; a Writer writes JSON
 * a value at a time into a strings.Builder, compact or indented, escaping strings as it goes.
 *
 *     match json.parse(text) {
 *         case Ok(document) => {
 *             defer json.free_value(&document)
 *             name :: json.as_string(json.get(&document, "name") or_return null) or_return null
 *         }
 *         case Error(error) => log_warn("not JSON at line %, column %", error.line, error.column)
 *     }
 *
 *     builder := strings.make_builder()
 *     writer := json.make_writer(&builder)
 *     json.begin_object(&writer)
 *     json.write_name(&writer, "count")
 *     json.write_integer(&writer, 3)
 *     json.end_object(&writer)
 *     // json.writer_ok(&writer) and strings.builder_string(&builder) is {"count":3}
 */
package json

import tiers from "std:tiers"

/** This package's tier: a parsed tree and the writer's builder need an Allocator in context. */
PACKAGE_TIER :: tiers.Tier.Allocating
