#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdlib>
#include <format>
#include <functional>
#include <limits>
#include <map>
#include <mutex>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <thread>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

#include "error/reporting.h"
#include "front_end/bounds.h"

/*
 * docs/types.md, Bounds Checking. At each point in a body, what's known about integers is a set of
 * facts a - b <= c between terms: integer locals, the counts of local arrays and views, the counts
 * of paths like p.items, and zero. An index i into something with count n is in bounds when the
 * facts give 0 <= i and i <= n - 1; facts are combined like shortest paths in a graph.
 *
 * Facts come from definitions and assignments, the conditions of ifs and while loops (and what
 * follows an if whose other branch doesn't), for loops, runtime.assert, and types (unsigned, narrow,
 * enums). Assigning a local forgets what's known about it; a call or a store through a pointer
 * forgets what's known about paths through pointers, and about locals whose address was taken,
 * since either may have changed them. Where paths meet, what both imply is kept.
 *
 * A loop's head keeps what holds every time around: starting from everything known before it, of
 * the values still in scope (not what types alone give, nor a switch's cases' own locals), it
 * goes around quietly, keeping what coming back around still gives (loosened a few times, like
 * i <= n - 1 to i <= n, then to the constants the body compares against, and dropped if it keeps
 * loosening past them), until that settles; then once more, reporting.
 *
 * An if expression's integer value is a term of its own, which each branch says is its value. A store
 * into one field of what a local reaches keeps what's known of the others, whose bytes are apart.
 *
 * Integers wrap, so i + 1 is only known to be one more than i, and a comparison of i + 1 only says
 * something about i, when i is bounded by a count or a constant already. A sum of two terms, like at + i,
 * is a term of its own too, standing for the sum as it's computed, wrapped or not: what a comparison of
 * it says holds for an index that's the same sum, until either changes.
 */

namespace hemera {

	namespace {

		bool is_text(InternedString value, std::string_view text) {
			return value != nullptr && std::string_view(*value) == text;
		}

		std::string text_of(InternedString value) {
			return value != nullptr ? std::string(std::string_view(*value)) : std::string("_");
		}

		bool is_assign(const ast::Node* node) {
			return TokenType::OPERATOR_ASSIGN == node->value.type;
		}

		bool is_compound_assignment(TokenType op) {
			const TokenType operators[] = {
				TokenType::OPERATOR_ASSIGN_ADD, TokenType::OPERATOR_ASSIGN_SUB, TokenType::OPERATOR_ASSIGN_MUL,
				TokenType::OPERATOR_ASSIGN_DIV, TokenType::OPERATOR_ASSIGN_MOD, TokenType::OPERATOR_ASSIGN_REMAINDER,
				TokenType::OPERATOR_ASSIGN_BITWISE_AND, TokenType::OPERATOR_ASSIGN_BITWISE_OR,
				TokenType::OPERATOR_ASSIGN_BITWISE_XOR, TokenType::OPERATOR_ASSIGN_LEFT_SHIFT,
				TokenType::OPERATOR_ASSIGN_RIGHT_SHIFT_ARITHMETIC, TokenType::OPERATOR_ASSIGN_RIGHT_SHIFT_LOGICAL,
				TokenType::OPERATOR_ASSIGN_AND, TokenType::OPERATOR_ASSIGN_OR,
			};
			return std::find(std::begin(operators), std::end(operators), op) != std::end(operators);
		}

		bool is_assignment(const ast::Node* node) {
			return ast::NodeType::BINARY_OPERATOR == node->node_type && node->children.size() == 2
				&& (is_assign(node) || is_compound_assignment(node->value.type));
		}

		bool is_wildcard(const ast::Node* node) {
			return ast::NodeType::UNDERSCORE == node->node_type;
		}

		bool is_postfix_marker(const ast::Node* node) {
			return ast::NodeType::DOT_ACCESS == node->node_type
				|| ast::NodeType::PAREN_GROUP == node->node_type
				|| ast::NodeType::ARRAY_DIMENSION == node->node_type
				|| (ast::NodeType::UNARY_OPERATOR == node->node_type && TokenType::OPERATOR_DEREFERENCE == node->value.type);
		}

		bool is_range(const ast::Node* node) {
			return ast::NodeType::BINARY_OPERATOR == node->node_type
				&& (TokenType::OPERATOR_RANGE_EXCLUSIVE == node->value.type || TokenType::OPERATOR_RANGE_INCLUSIVE == node->value.type);
		}

		TypeInfo const* base(TypeInfo const* type) {
			return type != nullptr ? get_base_type(type) : nullptr;
		}

		bool is_variant(TypeInfo const* type, TypeInfoVariant variant) {
			type = base(type);
			return type != nullptr && variant == type->variant;
		}

		bool is_unsigned(TypeInfo const* type) {
			type = base(type);
			return type != nullptr && TypeInfoVariant::INTEGER == type->variant && !static_cast<TypeInfoInteger const*>(type)->is_signed;
		}

		/*
		 * An array's or string's elements: static arrays have a count that's a constant, which is so through a pointer
		 * too, like p[i] with p a ptr[u8[8]]; a view or dynamic array through a pointer may change, and isn't followed.
		 */
		bool is_indexable(TypeInfo const* type) {
			type = base(type);
			if (type != nullptr && TypeInfoVariant::POINTER == type->variant) {
				TypeInfo const* pointed = base(static_cast<TypeInfoPointer const*>(type)->base_type);
				return pointed != nullptr && TypeInfoVariant::ARRAY == pointed->variant
					&& ArrayType::STATIC == static_cast<TypeInfoArray const*>(pointed)->array_type;
			}
			return type != nullptr && (TypeInfoVariant::ARRAY == type->variant
				|| (TypeInfoVariant::STRING == type->variant && !static_cast<TypeInfoString const*>(type)->is_raw));
		}

		// What a name's type is to the proof: an untyped string's, like a constant's, is string.
		TypeInfo* type_as_indexed(const CheckedNode& found) {
			return found.type == nullptr && ValueKind::UNTYPED_STRING == found.kind ? BUILTIN_string : found.type;
		}

		// Through a pointer too, like p[i] with p a ptr[u8[8]], which indexes what it points to.
		std::optional<int64_t> static_count(TypeInfo const* type) {
			type = base(type);
			if (type != nullptr && TypeInfoVariant::POINTER == type->variant) {
				type = base(static_cast<TypeInfoPointer const*>(type)->base_type);
			}
			if (type != nullptr && TypeInfoVariant::ARRAY == type->variant
				&& ArrayType::STATIC == static_cast<TypeInfoArray const*>(type)->array_type) {
				return static_cast<int64_t>(static_cast<TypeInfoArray const*>(type)->count);
			}
			return std::nullopt;
		}

		/*
		 * What a struct's integer field is at most, from its #at_most (docs/types.md, Bounds Checking): through a pointer
		 * to the struct, and through its using members and anonymous structs, as the field's reached; none for a field
		 * without it, or what isn't a struct.
		 */
		std::optional<int64_t> field_at_most(TypeInfo const* container, InternedString name) {
			TypeInfo const* type = container != nullptr ? base(container) : nullptr;
			if (type != nullptr && TypeInfoVariant::POINTER == type->variant) {
				TypeInfo const* pointee = static_cast<TypeInfoPointer const*>(type)->base_type;
				type = pointee != nullptr ? base(pointee) : nullptr;
			}
			if (type == nullptr || TypeInfoVariant::STRUCT != type->variant || name == nullptr) {
				return std::nullopt;
			}
			auto structure = static_cast<TypeInfoStruct const*>(type);
			for (const StructMember& member : structure->members) {
				if (member.name == name && !member.is_using) {
					return member.has_at_most ? std::optional<int64_t>(static_cast<int64_t>(member.at_most)) : std::nullopt;
				}
			}
			for (const StructMember& member : structure->members) {
				if (member.is_using) {
					if (auto found = field_at_most(member.member_type, name)) {
						return found;
					}
				}
			}
			return std::nullopt;
		}

		// The largest of an enum's values, which a value of it can be at most: it's one of its members.
		std::optional<int64_t> enum_maximum(TypeInfo const* type) {
			type = base(type);
			if (type == nullptr || TypeInfoVariant::ENUM != type->variant) {
				return std::nullopt;
			}
			auto enumeration = static_cast<TypeInfoEnum const*>(type);
			uint64_t largest = 0;
			for (uint64_t value : enumeration->values) {
				largest = std::max(largest, value);
			}
			if (enumeration->values.empty() || largest > static_cast<uint64_t>(std::numeric_limits<int64_t>::max() / 4)) {
				return std::nullopt;
			}
			return static_cast<int64_t>(largest);
		}

		std::optional<int64_t> enum_value(TypeInfo const* type, InternedString member) {
			type = base(type);
			if (type == nullptr || TypeInfoVariant::ENUM != type->variant || member == nullptr) {
				return std::nullopt;
			}
			auto enumeration = static_cast<TypeInfoEnum const*>(type);
			for (size_t i = 0; i < enumeration->members.size() && i < enumeration->values.size(); ++i) {
				if (*enumeration->members[i] == *member
					&& enumeration->values[i] <= static_cast<uint64_t>(std::numeric_limits<int64_t>::max())) {
					return static_cast<int64_t>(enumeration->values[i]);
				}
			}
			return std::nullopt;
		}

		bool parse_integer(std::string_view text, int64_t& value) {
			std::string digits;
			for (char c : text) {
				if (c != '_') {
					digits.push_back(c);
				}
			}
			int radix = 10;
			size_t start = 0;
			if (digits.size() > 2 && digits[0] == '0' && (digits[1] == 'x' || digits[1] == 'X')) {
				radix = 16;
				start = 2;
			}
			else if (digits.size() > 2 && digits[0] == '0' && (digits[1] == 'b' || digits[1] == 'B')) {
				radix = 2;
				start = 2;
			}
			if (start >= digits.size()) {
				return false;
			}
			char* end = nullptr;
			const unsigned long long parsed = std::strtoull(digits.c_str() + start, &end, radix);
			if (end == nullptr || *end != '\0' || parsed > static_cast<unsigned long long>(std::numeric_limits<int64_t>::max())) {
				return false;
			}
			value = static_cast<int64_t>(parsed);
			return true;
		}

		// What's big enough to stand for no bound at all, with room to add to it.
		constexpr int64_t UNBOUNDED = std::numeric_limits<int64_t>::max() / 4;
		// Counts are at most this, since what they count is in memory
		constexpr int64_t LARGEST_COUNT = int64_t{ 1 } << 60;

		// ---------------------------------------------------------------------------------------------
		// Facts

		using Term = size_t;
		// The term that's always zero, which facts about constants are relative to
		constexpr Term ZERO = 0;

		/*
		 * What a term reads, from the local it starts at (docs/types.md, What a Call Keeps): the members and elements it
		 * goes through (steps), as keys like SWindow.pos, hdr.count or elem:n4, a #union's members all SName.*; the
		 * objects it goes through, the integer it ends at too (objects); and those reached through a pointer, which may be
		 * anywhere, the local itself when its address is taken, and an index's local when its is (roots), by type_key.
		 */
		struct Footprint {
			std::vector<std::string> steps;
			std::vector<std::string> objects;
			std::vector<std::string> roots;
		};

		enum class TermKind : uint8_t {
			ZERO,
			// An integer local
			LOCAL,
			// A local array's, view's or string's count
			COUNT,
			// A count through members or a pointer, like p.items.count
			PATH,
			// A sum of two terms, like at + i, as it's computed
			SUM,
		};

		struct TermInfo {
			TermKind kind = TermKind::ZERO;
			// The local it's about, or a path's first
			const void* local = nullptr;
			bool nonnegative = false;
			// A path through a pointer, which anything that writes memory may change
			bool through_pointer = false;
			// A count of elements, which is at most LARGEST_COUNT; an integer field isn't
			bool is_count = false;
			// The most its type holds, for an unsigned type narrower than 64 bits
			std::optional<int64_t> maximum;
			// A path's steps from its local, like ^.name[L3] or ^.count#; empty for other kinds
			std::string path = {};
			// What memory it reads, for whether a store or a call may change it; none when that isn't known
			std::optional<Footprint> footprint = {};
		};

		/*
		 * Whether two paths from one local reach memory that can't overlap: they part at two members of one struct whose
		 * bytes are apart (member_bytes), like ^.name@0+32[L3] and ^.count@32+8#. Anything else, an element at another
		 * index, one path inside the other, or a member whose place isn't known, may be the same memory.
		 */
		/*
		 * Where a struct's member is, as a path's step writes it: @offset+size in bytes, for a member the struct has
		 * itself, a #union's too, whose are all at 0; nothing for one it doesn't, like one an anonymous struct brings
		 * in, or a type that isn't a struct, which disjoint_paths then takes to overlap anything.
		 */
		std::string member_bytes(TypeInfo const* container, InternedString name) {
			TypeInfo const* type = container != nullptr ? base(container) : nullptr;
			if (type != nullptr && TypeInfoVariant::POINTER == type->variant) {
				TypeInfo const* pointee = static_cast<TypeInfoPointer const*>(type)->base_type;
				type = pointee != nullptr ? base(pointee) : nullptr;
			}
			if (type == nullptr || TypeInfoVariant::STRUCT != type->variant) {
				return {};
			}
			for (const StructMember& member : static_cast<TypeInfoStruct const*>(type)->members) {
				if (member.name == name && member.member_type != nullptr) {
					return std::format("@{}+{}", member.offset, base(member.member_type)->size);
				}
			}
			return {};
		}

		/*
		 * With in_place, also that neither goes on through a pointer from where they part, which may lead back to the
		 * other's memory, as a struct's pointer to itself does.
		 */
		bool disjoint_paths(std::string_view a, std::string_view b, bool in_place = false) {
			auto next_step = [](std::string_view path, size_t at) {
				size_t end = at + 1;
				if (path[at] == '[') {
					end = path.find(']', at);
					end = end == std::string_view::npos ? path.size() : end + 1;
				}
				else if (path[at] == '.') {
					while (end < path.size() && path[end] != '.' && path[end] != '[' && path[end] != '^' && path[end] != '#') {
						++end;
					}
				}
				return path.substr(at, end - at);
			};
			size_t i = 0;
			while (i < a.size() && i < b.size()) {
				const std::string_view left = next_step(a, i);
				const std::string_view right = next_step(b, i);
				if (left != right) {
					if (in_place && (a.substr(i).find('^') != std::string_view::npos || b.substr(i).find('^') != std::string_view::npos)) {
						return false;
					}
					// Two members, each with where it is: apart when their bytes are
					auto bytes = [](std::string_view step, uint64_t& start, uint64_t& size) {
						const size_t at = step.find('@');
						const size_t plus = step.find('+');
						if (step.empty() || step[0] != '.' || at == std::string_view::npos || plus == std::string_view::npos || plus < at) {
							return false;
						}
						start = std::strtoull(std::string(step.substr(at + 1, plus - at - 1)).c_str(), nullptr, 10);
						size = std::strtoull(std::string(step.substr(plus + 1)).c_str(), nullptr, 10);
						return true;
					};
					uint64_t left_start = 0, left_size = 0, right_start = 0, right_size = 0;
					return bytes(left, left_start, left_size) && bytes(right, right_start, right_size)
						&& (left_start + left_size <= right_start || right_start + right_size <= left_start);
				}
				i += left.size();
			}
			return false;
		}

		// ---------------------------------------------------------------------------------------------
		// What a term reads, and what a store or a call writes

		/*
		 * Memory holds what its types say, as a pointer's type is trusted to say what it points to (docs/types.md, What a
		 * Call Keeps): an object of one type is never also one of another, except that a member is inside its struct, an
		 * element inside its array, and a #union's members share their bytes. So a store changes what a path reads only
		 * when the path goes through what's stored, or starts inside it.
		 *
		 * Types are told apart by a key (type_key) that merges those code may reach one as the other through a cast:
		 * scalars of a size, whatever they are, as a u32 may be read as an f32 or a pointer as a uintptr; the count, data,
		 * capacity and allocator of every array view, dynamic array and string, which runtime's ResizableArray, ArrayView
		 * and StringView reach as fields; and structs and unions by name. Merging only makes more of them overlap.
		 */

		// runtime's ResizableArray, ArrayView or StringView, which a view's, a dynamic array's or a string's fields are.
		bool is_header_struct(TypeInfo const* type) {
			type = base(type);
			if (type == nullptr || TypeInfoVariant::STRUCT != type->variant) {
				return false;
			}
			const InternedString name = static_cast<TypeInfoStruct const*>(type)->name;
			return is_text(name, "ResizableArray") || is_text(name, "ArrayView") || is_text(name, "StringView");
		}

		// A count and a pointer to elements somewhere else: a view, a dynamic array, a string, or runtime's struct for one.
		bool is_header(TypeInfo const* type) {
			type = base(type);
			if (type == nullptr) {
				return false;
			}
			if (TypeInfoVariant::ARRAY == type->variant) {
				return ArrayType::STATIC != static_cast<TypeInfoArray const*>(type)->array_type;
			}
			if (TypeInfoVariant::STRING == type->variant) {
				return !static_cast<TypeInfoString const*>(type)->is_raw;
			}
			return is_header_struct(type);
		}

		// A scalar: one value of a size, which may be read as another of that size.
		bool is_scalar(TypeInfo const* type) {
			const TypeInfoVariant variant = type->variant;
			return TypeInfoVariant::INTEGER == variant || TypeInfoVariant::BOOLEAN == variant || TypeInfoVariant::CHAR == variant
				|| TypeInfoVariant::ENUM == variant || TypeInfoVariant::FLOAT == variant || TypeInfoVariant::POINTER == variant
				|| TypeInfoVariant::FUNCTION == variant || TypeInfoVariant::TYPE == variant || TypeInfoVariant::STRING == variant;
		}

		// What a type is known as, for whether objects of two types may be the same memory; never empty.
		std::string type_key(TypeInfo const* type) {
			type = base(type);
			if (type == nullptr) {
				return "?";
			}
			if (is_header(type)) {
				return "hdr";
			}
			if (is_scalar(type)) {
				return std::format("n{}", type->size);
			}
			if (TypeInfoVariant::ARRAY == type->variant) {
				auto array = static_cast<TypeInfoArray const*>(type);
				return std::format("a{}:{}", array->count, type_key(array->element_type));
			}
			if (TypeInfoVariant::STRUCT == type->variant) {
				return "S" + text_of(static_cast<TypeInfoStruct const*>(type)->name);
			}
			if (TypeInfoVariant::UNION == type->variant) {
				return "U" + text_of(static_cast<TypeInfoUnion const*>(type)->name);
			}
			return std::format("v{}:{}", static_cast<int>(type->variant), type->size);
		}

		/*
		 * Adds the keys of a type and of everything held in it, not through a pointer: its members, elements, lanes and
		 * variants. False when a type isn't known, which may hold anything.
		 */
		bool add_contained(TypeInfo const* type, std::set<std::string>& into, std::unordered_set<TypeInfo const*>& seen) {
			type = base(type);
			if (type == nullptr) {
				return false;
			}
			into.insert(type_key(type));
			if (!seen.insert(type).second) {
				return true;
			}
			if (is_header(type)) {
				// The count, data and capacity, and a dynamic array's allocator
				into.insert("n8");
				into.insert("SAllocator");
				return true;
			}
			if (is_scalar(type) || TypeInfoVariant::VOID == type->variant) {
				return true;
			}
			bool known = true;
			if (TypeInfoVariant::STRUCT == type->variant) {
				for (const StructMember& member : static_cast<TypeInfoStruct const*>(type)->members) {
					known = add_contained(member.member_type, into, seen) && known;
				}
			}
			else if (TypeInfoVariant::ARRAY == type->variant) {
				known = add_contained(static_cast<TypeInfoArray const*>(type)->element_type, into, seen);
			}
			else if (TypeInfoVariant::UNION == type->variant) {
				auto tagged = static_cast<TypeInfoUnion const*>(type);
				if (tagged->tag_type != nullptr) {
					known = add_contained(tagged->tag_type, into, seen);
				}
				for (const UnionVariant& variant : tagged->variants) {
					for (TypeInfo* each : variant.types) {
						known = add_contained(each, into, seen) && known;
					}
				}
			}
			else {
				// A vector's, a matrix's or a complex number's lanes, an any's pointer and type: scalars of any size
				for (const char* scalar : { "n1", "n2", "n4", "n8", "n16" }) {
					into.insert(scalar);
				}
			}
			return known;
		}

		// An object a pointer reaches: wherever it is, as far as the path knows.
		void enter(Footprint& footprint, TypeInfo const* object) {
			const std::string key = type_key(object);
			footprint.roots.push_back(key);
			footprint.objects.push_back(key);
		}

		void step_into(Footprint& footprint, const std::string& step, TypeInfo const* part) {
			footprint.steps.push_back(step);
			footprint.objects.push_back(type_key(part));
		}

		/*
		 * The steps from a struct to one of its members, by name, onto footprint: through its using members to the struct
		 * that has it, and what a using pointer points to. False when it has none by that name.
		 */
		bool member_steps(TypeInfo const* container, InternedString name, Footprint& footprint) {
			TypeInfo const* type = base(container);
			if (type == nullptr || TypeInfoVariant::STRUCT != type->variant || name == nullptr) {
				return false;
			}
			auto structure = static_cast<TypeInfoStruct const*>(type);
			const std::string prefix = "S" + text_of(structure->name) + ".";
			auto key = [&](InternedString member) {
				return structure->is_union ? prefix + "*" : prefix + text_of(member);
			};
			for (const StructMember& member : structure->members) {
				if (member.name == name && !member.is_using) {
					if (member.member_type == nullptr) {
						return false;
					}
					step_into(footprint, key(name), member.member_type);
					return true;
				}
			}
			for (const StructMember& member : structure->members) {
				if (!member.is_using || member.member_type == nullptr) {
					continue;
				}
				Footprint inside = footprint;
				step_into(inside, key(member.name), member.member_type);
				TypeInfo const* held = base(member.member_type);
				if (held != nullptr && TypeInfoVariant::POINTER == held->variant) {
					held = static_cast<TypeInfoPointer const*>(held)->base_type;
					if (held == nullptr) {
						continue;
					}
					enter(inside, held);
				}
				if (member_steps(held, name, inside)) {
					footprint = std::move(inside);
					return true;
				}
			}
			return false;
		}

		/*
		 * What a store, or a call, may write (docs/types.md, What a Call Keeps): a member or element, which changes what's
		 * read through it, and what's held in it, which a path reaching it through a pointer starts inside (steps and
		 * roots); an object stored whole through a pointer, which may be any of its type, and what's held in it (objects
		 * and roots); or anything at all.
		 */
		struct Effects {
			bool everything = false;
			std::set<std::string> steps;
			std::set<std::string> objects;
			std::set<std::string> roots;

			bool empty() const {
				return !everything && steps.empty() && objects.empty() && roots.empty();
			}

			// Adds what other writes; whether that's more than this wrote. Anything at all needs nothing else.
			bool merge(const Effects& other) {
				if (everything) {
					return false;
				}
				if (other.everything) {
					*this = Effects{};
					everything = true;
					return true;
				}
				const size_t before = steps.size() + objects.size() + roots.size();
				steps.insert(other.steps.begin(), other.steps.end());
				objects.insert(other.objects.begin(), other.objects.end());
				roots.insert(other.roots.begin(), other.roots.end());
				return steps.size() + objects.size() + roots.size() != before;
			}
		};

		Effects writes_everything() {
			Effects effects;
			effects.everything = true;
			return effects;
		}

		// A store into a member or an element, by its step's key, of the part's type.
		void store_part(Effects& effects, const std::string& step, TypeInfo const* part) {
			std::unordered_set<TypeInfo const*> seen;
			effects.steps.insert(step);
			effects.everything = !add_contained(part, effects.roots, seen) || effects.everything;
		}

		// A store of a whole object, which may be anywhere, like one through a pointer.
		void store_object(Effects& effects, TypeInfo const* object) {
			std::unordered_set<TypeInfo const*> seen;
			effects.objects.insert(type_key(object));
			effects.everything = !add_contained(object, effects.roots, seen) || effects.everything;
		}

		/*
		 * Whether what effects writes may change what a footprint reads: it goes through a member or element written, or an
		 * object of a type written whole, or starts inside what's written. Anything written may change what's unknown.
		 */
		bool touches(const Effects& effects, const std::optional<Footprint>& footprint) {
			if (effects.everything || !footprint.has_value()) {
				return !effects.empty();
			}
			for (const std::string& step : footprint->steps) {
				if (effects.steps.contains(step)) {
					return true;
				}
			}
			for (const std::string& object : footprint->objects) {
				if (effects.objects.contains(object)) {
					return true;
				}
			}
			for (const std::string& root : footprint->roots) {
				if (effects.roots.contains(root)) {
					return true;
				}
			}
			return false;
		}

		// A call that forgot what was known of a term: where it's written, and what it calls, null through a value.
		struct ForgottenBy {
			const ast::Node* call = nullptr;
			const Declaration* callee = nullptr;
		};

		// What's known: a - b <= c for each (a, b). Unreachable code knows everything.
		struct Facts {
			bool reachable = true;
			std::map<std::pair<Term, Term>, int64_t> bounds;
			/*
			 * Each term a call left nothing known of, by the last call to, until it's forgotten otherwise: what an index
			 * that isn't proven says it follows (forgotten_note). Only for that, so what's proven never depends on it.
			 */
			std::map<Term, ForgottenBy> forgotten = {};
		};

		Facts unreachable() {
			Facts facts;
			facts.reachable = false;
			return facts;
		}

		void add(Facts& facts, Term a, Term b, int64_t c) {
			if (a == b || c >= UNBOUNDED || c <= -UNBOUNDED) {
				return;
			}
			auto iter = facts.bounds.find({ a, b });
			if (iter == facts.bounds.end() || c < iter->second) {
				facts.bounds[{ a, b }] = c;
			}
		}

		struct Value {
			// term + offset, or with no term, offset alone; or not known at all
			bool known = false;
			Term term = ZERO;
			int64_t offset = 0;
			// Up to this much more than term + offset, like i + k with k from 0 to 2
			int64_t spread = 0;
			// What's known even when the value isn't, like x & 15 being at most 15
			std::optional<int64_t> at_most;
			// Or at most a term and an offset, like x % n being at most n - 1
			std::optional<std::pair<Term, int64_t>> at_most_term;
			bool nonnegative = false;
			// For a sum of two terms, like at + i, the term that's exactly it, whatever else is known
			std::optional<Term> sum;
			/*
			 * For a difference that can't wrap, like n - i, what was taken: at most this term and offset, so n - i - 1 is
			 * at least 0 too when i is proven at most n - 1. at_most_term is what it was taken from
			 */
			std::optional<std::pair<Term, int64_t>> taken;
		};

		Value constant(int64_t c) {
			Value value;
			value.known = true;
			value.offset = c;
			return value;
		}

		Value of_term(Term term) {
			Value value;
			value.known = true;
			value.term = term;
			return value;
		}

		// A loop, or a switch, which break leaves: what's known where each break and continue is.
		// A loop, a switch, or a compute block, whose gives are its breaks, and which break and continue pass through.
		struct LoopFrame {
			std::vector<Facts> breaks;
			std::vector<Facts> continues;
			bool is_switch = false;
			bool computes = false;
		};

		// The loops and switches, innermost last, past the compute blocks between.
		std::vector<LoopFrame*> breakables_of(std::vector<LoopFrame>& loops) {
			std::vector<LoopFrame*> result;
			for (LoopFrame& frame : loops) {
				if (!frame.computes) {
					result.push_back(&frame);
				}
			}
			return result;
		}

		/*
		 * What a function leaves a count or an integer field at, through a pointer parameter, at every return: the
		 * parameter by its place, and the term's path from what it points to (ParamWrite::term); at least least and at most
		 * most; and for each anchor, from lo to hi more than it, an anchor being an integer parameter's value on entry,
		 * by its place, or with none, the term's own value on entry. So a function that resizes array to n leaves its count
		 * 0 more than n, and one that only calls array_add on it leaves it 1 more than it was.
		 */
		struct LeftAnchor {
			std::optional<size_t> parameter;
			std::optional<int64_t> lo;
			std::optional<int64_t> hi;
		};

		struct LeftBound {
			size_t parameter = 0;
			std::string term;
			std::optional<int64_t> least;
			std::optional<int64_t> most;
			std::vector<LeftAnchor> anchors;
		};

		/*
		 * What a function's integer result is proven to be at every return, once every body is checked: at most a
		 * constant, and at most an array parameter's count, by the parameter's place. For a view, a dynamic array or a
		 * string, what its count is at every return instead (counted): at least count_least and at most count_most, and
		 * the value of an integer parameter, or an array parameter's count, as it was on entry, by its place.
		 */
		struct ResultBound {
			bool known = false;
			std::optional<int64_t> most;
			// Whether every return is at least 0: what an unsigned result's type says, proven for a signed one
			bool nonnegative = false;
			std::optional<size_t> parameter;
			bool counted = false;
			std::optional<int64_t> count_least;
			std::optional<int64_t> count_most;
			std::optional<size_t> count_parameter;
			/*
			 * For a bool, optional or result: a bool parameter, by its place, that was true on entry whenever the result
			 * succeeds, true, Some or Ok (record_guard), as expect's condition is when it gives true
			 */
			std::optional<size_t> guard;
			// What it leaves in memory it's given: counts and integer fields through its pointer parameters (LeftBound)
			std::vector<LeftBound> left = {};
			// Whether more may be true of it than this says, since a body with errors it depends on says nothing
			bool guessed = false;
		};

		// Whether a type is an optional or a result, which ? takes: an instance of base's Optional or Result.
		bool is_fallible(TypeInfo const* type) {
			type = base(type);
			if (type == nullptr || TypeInfoVariant::UNION != type->variant) {
				return false;
			}
			const std::string name = text_of(static_cast<TypeInfoUnion const*>(type)->name);
			return name.starts_with("Optional[") || name.starts_with("Result[");
		}

		// Whether a function's result can say it succeeded, which a guard is for: a bool, an optional or a result.
		bool is_guarding(TypeInfo const* type) {
			return is_variant(type, TypeInfoVariant::BOOLEAN) || is_fallible(type);
		}

		// Whether a function's result has a count that isn't a constant: a view's, a dynamic array's or a string's.
		bool is_counted(TypeInfo const* type) {
			return is_indexable(type) && !static_count(type).has_value() && !is_variant(type, TypeInfoVariant::POINTER);
		}

		struct Summaries;

		/*
		 * Which function type a type is, for calls through values of it: by its parameters' and results' types, as two
		 * written apart are the same type, and by the TypeInfo of each struct, union, enum and builtin it names. Empty for
		 * a type that isn't a function's.
		 */
		std::string identity_of(TypeInfo const* type) {
			type = base(type);
			if (type == nullptr) {
				return "?";
			}
			const TypeInfoVariant variant = type->variant;
			if (TypeInfoVariant::FUNCTION == variant) {
				auto function = static_cast<TypeInfoFunction const*>(type);
				std::string text = "fn(";
				for (const FunctionInput& input : function->input) {
					text += identity_of(input.type) + ",";
				}
				text += ")(";
				for (const FunctionOutput& output : function->output) {
					text += identity_of(output.type) + ",";
				}
				text += std::format("){}{}{}", function->never_returns ? "!" : "", function->no_context ? "n" : "",
					static_cast<const void*>(function->calling_convention));
				return text;
			}
			if (TypeInfoVariant::POINTER == variant) {
				auto pointer = static_cast<TypeInfoPointer const*>(type);
				return std::format("p{}{}[{}]", pointer->is_mutable ? "m" : "", pointer->is_relative ? "r" : "",
					pointer->base_type != nullptr ? identity_of(pointer->base_type) : std::string("raw"));
			}
			if (TypeInfoVariant::ARRAY == variant) {
				auto array = static_cast<TypeInfoArray const*>(type);
				return std::format("a{}{}{}[{}]", static_cast<int>(array->array_type), array->count, array->is_mutable ? "m" : "",
					identity_of(array->element_type));
			}
			return std::format("{}", static_cast<const void*>(type));
		}

		std::string function_identity(TypeInfo const* type) {
			return is_variant(type, TypeInfoVariant::FUNCTION) ? identity_of(type) : std::string();
		}

		/*
		 * What calls may write, once every body is checked (check_pending_bounds): each function with a checked body's,
		 * its calls' included, and for a call through a function value, by the function's type, what any function that may
		 * be such a value writes (FunctionValues).
		 */
		/*
		 * A write through a pointer a function is given, as a caller sees it (docs/types.md, What a Call Keeps): the
		 * parameter, by its place; the path from what it points to, as a chain's path has it after the pointer's ^, like
		 * .count or .items@8+24.count, empty for all of it, never through another pointer or an element; the count or
		 * integer field that changes with it, as a term's path from there, like .items@8+24 for that array's count or
		 * .n@0+8# for a field, when it's one; and what it writes by type, for whatever the caller reaches it by otherwise.
		 */
		struct ParamWrite {
			size_t parameter = 0;
			std::string path;
			std::optional<std::string> term;
			Effects effects;
		};

		/*
		 * What a call may write: through each pointer parameter, in place (ParamWrite), which a caller that gives a path
		 * keeps apart from the rest of what that path's local reaches; and everything else, by type (other). all is the
		 * two together, by type, for where what was given isn't known.
		 */
		struct CallWrites {
			Effects other;
			std::vector<ParamWrite> through;
			Effects all;

			// Adds a write by type; whether that's more than was written.
			bool add_other(const Effects& effects) {
				const bool more = other.merge(effects);
				all.merge(effects);
				return more;
			}

			/*
			 * Adds a write through a parameter, or by type once there are many, which only happens for deeply nested
			 * structs; whether that's more than was written.
			 */
			bool add_through(size_t parameter, const std::string& path, const std::optional<std::string>& term, const Effects& effects) {
				if (other.everything) {
					return false;
				}
				for (ParamWrite& each : through) {
					if (each.parameter == parameter && each.path == path && each.term == term) {
						all.merge(effects);
						return each.effects.merge(effects);
					}
				}
				if (through.size() >= 64 || path.size() > 512) {
					return add_other(effects);
				}
				through.push_back(ParamWrite{ parameter, path, term, effects });
				all.merge(effects);
				return true;
			}

			// Anything at all: nothing else is needed.
			bool writes_anything() const {
				return other.everything;
			}
		};

		CallWrites written_by_type(const Effects& effects) {
			CallWrites writes;
			writes.add_other(effects);
			return writes;
		}

		struct KnownEffects {
			std::unordered_map<const Declaration*, CallWrites> functions;
			std::unordered_map<std::string, Effects> values;
		};

		struct Analysis {
			const CheckedBody& checked;
			TypeInfoFunction const* function;
			const std::string& file_path;
			std::vector<TermInfo> terms{ TermInfo{} };
			std::map<std::pair<TermKind, std::string>, Term> term_keys;
			// Locals whose address is taken somewhere, so anything that writes memory may change them
			std::unordered_set<const void*> address_taken;
			std::vector<LoopFrame> loops;
			size_t errors = 0;
			std::unordered_set<const ast::Node*> reported;
			// While working out what holds each time around a loop: report nothing
			size_t quiet = 0;
			// The locals a path's indexes are, like i in items[i].count, which change what it's about
			std::map<Term, std::vector<const void*>> indexed_by;
			// Each sum term's two terms, which changing either forgets it
			std::map<Term, std::pair<Term, Term>> sums;
			/*
			 * Locals a defer assigns, which change wherever its block is left, a loop's every turn included: nothing is
			 * known of them, so each read is a value of its own (find_deferred_writes)
			 */
			std::unordered_set<const void*> deferred_writes = {};
			/*
			 * The locals a definition has made, and of those, the ones whose block the walk is in, in the order they were
			 * made (scope), so a term of one that isn't is of a value that's gone (is_gone)
			 */
			std::unordered_set<const void*> declared = {};
			std::unordered_set<const void*> in_scope = {};
			std::vector<const void*> scope = {};
			// The loops gone around once quietly, whose terms that makes are made (walk_around)
			std::unordered_set<const ast::Node*> made_terms_of = {};
			// How many such reads there have been, which numbers each one's term
			size_t unknown_reads = 0;
			/*
			 * The constants the body compares against, a step either side, and their negations: where a loop's bound
			 * that keeps loosening is tried before it's dropped (widen), like a counter kept below a fixed array's count
			 */
			std::set<int64_t> thresholds = {};
			/*
			 * What each function with a checked body may write, its calls' included, which a call to it forgets what's
			 * known of (check_pending_bounds); null before every body's checked, when a call may write anything
			 */
			const KnownEffects* effects = nullptr;
			// Whether what isn't proven is only counted, not reported, as where a body's first checked
			bool silent = false;
			// What's known of other functions' results, once every body is checked; null before (check_pending_bounds)
			Summaries* summaries = nullptr;
			/*
			 * While working out this function's own result's bound (summarize): whether a return's been seen, the most
			 * every one gives, and for each parameter, whether every one's at most its count
			 */
			bool collecting = false;
			bool returns_seen = false;
			std::optional<int64_t> return_most = {};
			// Whether every return seen is at least 0
			bool return_nonnegative = false;
			std::vector<bool> return_within = {};
			/*
			 * And for a result with a count (is_counted): the least and the most every return's count is, and for each
			 * parameter, whether every one's count is its value, or its count, on entry
			 */
			std::optional<int64_t> count_least = {};
			std::optional<int64_t> count_most = {};
			std::vector<bool> count_equal = {};
			/*
			 * And for a result that can say it succeeded (is_guarding): each bool parameter's value on entry, as a term of
			 * its own, and whether every return that succeeds is proven to have it true (record_guard)
			 */
			std::vector<std::optional<Term>> flags = {};
			std::vector<bool> guard_holds = {};
			/*
			 * Each parameter's value on entry, an integer's or an array's count, as a term of its own that reassigning the
			 * parameter doesn't change, which a return's compared with; none for another kind
			 */
			std::vector<std::optional<Term>> entries = {};
			/*
			 * And what it leaves in memory it's given (LeftBound): each count or field it writes through a pointer
			 * parameter, as a term now and as one for its value on entry, and what every return so far has had of each,
			 * none when any leaves early in a way that isn't followed (leaves_early)
			 */
			struct LeftCandidate {
				size_t parameter = 0;
				std::string term;
				Term now = ZERO;
				Term entry = ZERO;
			};
			std::vector<LeftCandidate> left_candidates = {};
			std::vector<LeftBound> left_bounds = {};
			bool left_seen = false;
			/*
			 * Where to record what's proven of each integer division's divisor (note_divisor), by its operator's node:
			 * 0 for not proven nonzero, 1 for at least 1, 2 for at least 1 and at most what its type holds; null for
			 * nothing recorded
			 */
			std::unordered_map<const ast::Node*, int>* divisors = nullptr;
			// Where to add the constants met whose values have to be computed (computed_constant); null for nowhere
			std::vector<Declaration*>* wanted = nullptr;
		};

		ResultBound result_of(Summaries& summaries, const Declaration* declaration);

		void report(Analysis& analysis, const ast::Node* where, const std::string& details, ErrorCode code = ErrorCode::E4031) {
			if (analysis.quiet > 0 || !analysis.reported.insert(where).second) {
				return;
			}
			if (analysis.silent) {
				++analysis.errors;
				return;
			}
			report_at(code, analysis.file_path, analysis.checked.made, where, details);
			++analysis.errors;
		}

		const CheckedNode* found_at(const Analysis& analysis, const ast::Node* node) {
			auto iter = analysis.checked.nodes.find(node);
			return iter == analysis.checked.nodes.end() ? nullptr : &iter->second;
		}

		const CheckedNode* head_of(const Analysis& analysis, const ast::Node* node) {
			auto iter = analysis.checked.heads.find(node);
			return iter == analysis.checked.heads.end() ? nullptr : &iter->second;
		}

		Term term_for(Analysis& analysis, TermKind kind, const void* local, const std::string& path, bool nonnegative) {
			const std::string key = std::format("{}:{}", static_cast<const void*>(local), path);
			auto iter = analysis.term_keys.find({ kind, key });
			if (iter != analysis.term_keys.end()) {
				return iter->second;
			}
			const Term term = analysis.terms.size();
			const bool is_count = TermKind::COUNT == kind || (TermKind::PATH == kind && !path.ends_with('#'));
			analysis.terms.push_back(TermInfo{ kind, local, nonnegative || is_count,
				TermKind::PATH == kind && path.find('^') != std::string::npos, is_count, std::nullopt,
				TermKind::PATH == kind ? path : std::string() });
			analysis.term_keys[{ kind, key }] = term;
			return term;
		}

		// A term for an integer of type: at most what the type holds, when that's unsigned and narrower than 64 bits.
		Term bounded_by_type(Analysis& analysis, Term term, TypeInfo const* type) {
			TypeInfo const* integer = base(type);
			if (is_unsigned(type) && integer->size < 8) {
				analysis.terms[term].maximum = (int64_t{ 1 } << (8 * integer->size)) - 1;
			}
			return term;
		}

		Term local_term(Analysis& analysis, const void* local, TypeInfo const* type) {
			const Term term = bounded_by_type(analysis, term_for(analysis, TermKind::LOCAL, local, "", is_unsigned(type)), type);
			// A local integer is an object of its own, which memory reaches only when its address is taken
			if (type != nullptr && !analysis.terms[term].footprint.has_value()) {
				Footprint footprint;
				enter(footprint, type);
				analysis.terms[term].footprint = std::move(footprint);
			}
			return term;
		}

		/*
		 * The term for a + b, as it's computed: about the locals they're about, and through a pointer if either is, so
		 * what changes either forgets it. Not negative if neither is, as it wraps to what's still unsigned.
		 */
		Term sum_term(Analysis& analysis, Term a, Term b) {
			if (a > b) {
				std::swap(a, b);
			}
			const std::string key = std::format("{}+{}", a, b);
			auto iter = analysis.term_keys.find({ TermKind::SUM, key });
			if (iter != analysis.term_keys.end()) {
				return iter->second;
			}
			const TermInfo& left = analysis.terms[a];
			const TermInfo& right = analysis.terms[b];
			TermInfo info{ TermKind::SUM, nullptr, left.nonnegative && right.nonnegative, left.through_pointer || right.through_pointer,
				false, std::nullopt };
			std::vector<const void*> locals;
			for (Term each : { a, b }) {
				const TermInfo& part = analysis.terms[each];
				if (part.local != nullptr) {
					locals.push_back(part.local);
					info.through_pointer = info.through_pointer || analysis.address_taken.contains(part.local);
				}
				auto indexes = analysis.indexed_by.find(each);
				if (indexes != analysis.indexed_by.end()) {
					locals.insert(locals.end(), indexes->second.begin(), indexes->second.end());
				}
			}
			const Term term = analysis.terms.size();
			analysis.terms.push_back(info);
			analysis.term_keys[{ TermKind::SUM, key }] = term;
			analysis.indexed_by[term] = locals;
			analysis.sums[term] = { a, b };
			return term;
		}

		// The shortest-path closure of the facts: dist[a][b] is the least c known for b - a <= c.
		struct Closure {
			std::vector<Term> terms;
			std::unordered_map<Term, size_t> index;
			std::vector<std::vector<int64_t>> distance;
			bool contradiction = false;
		};

		Closure close(const Analysis& analysis, const Facts& facts, const std::vector<Term>& wanted) {
			Closure closure;
			auto include = [&](Term term) {
				if (closure.index.emplace(term, closure.terms.size()).second) {
					closure.terms.push_back(term);
				}
			};
			include(ZERO);
			for (Term term : wanted) {
				include(term);
			}
			for (const auto& [pair, c] : facts.bounds) {
				include(pair.first);
				include(pair.second);
			}
			const size_t n = closure.terms.size();
			closure.distance.assign(n, std::vector<int64_t>(n, UNBOUNDED));
			for (size_t i = 0; i < n; ++i) {
				closure.distance[i][i] = 0;
				// Unsigned locals and counts are at least zero: 0 - t <= 0
				if (analysis.terms[closure.terms[i]].nonnegative) {
					closure.distance[i][closure.index[ZERO]] = 0;
				}
				// And a narrow one at most its type's largest: t - 0 <= maximum
				if (const auto& maximum = analysis.terms[closure.terms[i]].maximum) {
					int64_t& edge = closure.distance[closure.index[ZERO]][i];
					edge = std::min(edge, *maximum);
				}
			}
			for (const auto& [pair, c] : facts.bounds) {
				// a - b <= c: an edge from b to a
				int64_t& edge = closure.distance[closure.index[pair.second]][closure.index[pair.first]];
				edge = std::min(edge, c);
			}
			for (size_t k = 0; k < n; ++k) {
				for (size_t i = 0; i < n; ++i) {
					if (closure.distance[i][k] >= UNBOUNDED) {
						continue;
					}
					for (size_t j = 0; j < n; ++j) {
						if (closure.distance[k][j] >= UNBOUNDED) {
							continue;
						}
						const int64_t through = closure.distance[i][k] + closure.distance[k][j];
						if (through < closure.distance[i][j]) {
							closure.distance[i][j] = std::max(through, -UNBOUNDED);
						}
					}
				}
			}
			for (size_t i = 0; i < n; ++i) {
				if (closure.distance[i][i] < 0) {
					closure.contradiction = true;
				}
			}
			return closure;
		}

		/*
		 * Whether a - b <= c follows from a's and b's types alone: from b being at least 0 and a at most what its type
		 * holds (0 for ZERO either side), as close gives every term it includes. Such a fact isn't written out where a
		 * closure is (join, widen, walk_around), as it says nothing close doesn't: one between two of a switch's cases'
		 * u32 locals, say, which writing out would make every case's locals terms of every proof after it.
		 */
		bool implied_by_types(const Analysis& analysis, Term a, Term b, int64_t c) {
			const bool b_nonnegative = ZERO == b || analysis.terms[b].nonnegative;
			const std::optional<int64_t> a_most = ZERO == a ? std::optional<int64_t>(0) : analysis.terms[a].maximum;
			return b_nonnegative && a_most.has_value() && c >= *a_most;
		}

		// add, unless the fact follows from the terms' types alone (implied_by_types).
		void add_unless_typed(const Analysis& analysis, Facts& facts, Term a, Term b, int64_t c) {
			if (!implied_by_types(analysis, a, b, c)) {
				add(facts, a, b, c);
			}
		}

		/*
		 * What's known on both paths to a point: each bound either path implies, at the looser of the
		 * two. Comparing what they imply, not only what's written, keeps i + 1 <= n on one path and
		 * start <= n on the other as start <= n.
		 */
		Facts join(const Analysis& analysis, const Facts& x, const Facts& y) {
			if (!x.reachable) {
				return y;
			}
			if (!y.reachable) {
				return x;
			}
			std::vector<Term> terms;
			for (const Facts* each : { &x, &y }) {
				for (const auto& [pair, c] : each->bounds) {
					terms.push_back(pair.first);
					terms.push_back(pair.second);
				}
			}
			const Closure left = close(analysis, x, terms);
			const Closure right = close(analysis, y, terms);
			if (left.contradiction) {
				return y;
			}
			if (right.contradiction) {
				return x;
			}
			// to - from <= the looser, for each from and to, by their places in left; UNBOUNDED for none
			const size_t n = left.terms.size();
			std::vector<size_t> in_right(n);
			for (size_t i = 0; i < n; ++i) {
				in_right[i] = right.index.at(left.terms[i]);
			}
			std::vector<int64_t> looser(n * n, UNBOUNDED);
			for (size_t i = 0; i < n; ++i) {
				for (size_t j = 0; j < n; ++j) {
					const int64_t a = left.distance[i][j];
					const int64_t b = right.distance[in_right[i]][in_right[j]];
					if (a < UNBOUNDED && b < UNBOUNDED) {
						looser[i * n + j] = std::max(a, b);
					}
				}
			}
			/*
			 * Each is written out but those that what's written gives anyway: one from the types (implied_by_types), or
			 * one through ZERO, like i - k <= 1023 from i <= 1023 and k >= 0. The looser of two closures is closed, so
			 * leaving those out loses nothing; writing them out made each term either path spoke of, like a switch's
			 * case's local, a term of every proof after the switch, though nothing but its type was known of it.
			 */
			const size_t zero = left.index.at(ZERO);
			Facts result;
			for (size_t i = 0; i < n; ++i) {
				for (size_t j = 0; j < n; ++j) {
					const int64_t c = looser[i * n + j];
					if (i == j || c >= UNBOUNDED) {
						continue;
					}
					const int64_t to_zero = looser[i * n + zero];
					const int64_t from_zero = looser[zero * n + j];
					if (i != zero && j != zero && to_zero < UNBOUNDED && from_zero < UNBOUNDED && c >= to_zero + from_zero) {
						continue;
					}
					add_unless_typed(analysis, result, left.terms[j], left.terms[i], c);
				}
			}
			// A call either path follows is what the point follows
			result.forgotten = x.forgotten;
			result.forgotten.insert(y.forgotten.begin(), y.forgotten.end());
			return result;
		}

		// Whether the facts give a - b <= c.
		bool proves(const Analysis& analysis, const Facts& facts, Term a, Term b, int64_t c) {
			if (!facts.reachable) {
				return true;
			}
			if (a == b) {
				return 0 <= c;
			}
			const Closure closure = close(analysis, facts, { a, b });
			if (closure.contradiction) {
				return true;
			}
			return closure.distance[closure.index.at(b)][closure.index.at(a)] <= c;
		}

		// Whether a value is at most what a count or a constant is, so adding to it can't wrap.
		bool is_bounded(const Analysis& analysis, const Facts& facts, Term term) {
			if (ZERO == term || analysis.terms[term].is_count) {
				return true;
			}
			const Closure closure = close(analysis, facts, { term });
			for (size_t j = 0; j < closure.terms.size(); ++j) {
				const TermInfo& other = analysis.terms[closure.terms[j]];
				// term - other <= c, with other a count or zero and c not too large
				const int64_t c = closure.distance[j][closure.index.at(term)];
				if ((TermKind::ZERO == other.kind || other.is_count) && c < LARGEST_COUNT) {
					return true;
				}
			}
			return false;
		}

		// a == b + c
		void add_equal(Facts& facts, Term a, Term b, int64_t c) {
			add(facts, a, b, c);
			add(facts, b, a, -c);
		}

		void add_value_equal(const Analysis& analysis, Facts& facts, Term term, const Value& value) {
			if (value.known) {
				if (value.term == term) {
					return;
				}
				// term == value.term + offset (up to spread more), which only holds if computing it didn't wrap
				if (value.offset + value.spread > 0 && !is_bounded(analysis, facts, value.term)) {
					return;
				}
				add(facts, term, value.term, value.offset + value.spread);
				add(facts, value.term, term, -value.offset);
				return;
			}
			if (value.at_most.has_value()) {
				add(facts, term, ZERO, *value.at_most);
			}
			if (value.at_most_term.has_value()) {
				add(facts, term, value.at_most_term->first, value.at_most_term->second);
			}
			if (value.nonnegative) {
				add(facts, ZERO, term, 0);
			}
		}

		Closure close(const Analysis& analysis, const Facts& facts, const std::vector<Term>& wanted);

		void forget(Facts& facts, const std::function<bool(Term)>& which) {
			for (auto iter = facts.bounds.begin(); iter != facts.bounds.end();) {
				if (which(iter->first.first) || which(iter->first.second)) {
					iter = facts.bounds.erase(iter);
				}
				else {
					++iter;
				}
			}
			std::erase_if(facts.forgotten, [&](const auto& entry) { return which(entry.first); });
		}

		/*
		 * Forget what's known of some terms, keeping what they implied of the terms beside them: i <= n and n <= 64, with
		 * n forgotten, leave i <= 64. Only the terms a forgotten one had a fact with are kept so, which is where what's
		 * implied through it goes, so the facts don't grow with every term the function has.
		 */
		void forget(const Analysis& analysis, Facts& facts, const std::function<bool(Term)>& which) {
			std::vector<Term> beside;
			bool any = false;
			for (const auto& [pair, c] : facts.bounds) {
				const bool first = which(pair.first);
				const bool second = which(pair.second);
				any = any || first || second;
				if (first != second) {
					const Term kept = first ? pair.second : pair.first;
					if (std::find(beside.begin(), beside.end(), kept) == beside.end()) {
						beside.push_back(kept);
					}
				}
			}
			if (!any) {
				return;
			}
			std::vector<std::tuple<Term, Term, int64_t>> implied;
			if (!beside.empty() && facts.reachable) {
				const Closure closure = close(analysis, facts, beside);
				if (!closure.contradiction) {
					beside.push_back(ZERO);
					for (Term a : beside) {
						for (Term b : beside) {
							const int64_t c = a != b ? closure.distance[closure.index.at(b)][closure.index.at(a)] : UNBOUNDED;
							if (c < UNBOUNDED) {
								implied.emplace_back(a, b, c);
							}
						}
					}
				}
			}
			forget(facts, which);
			for (const auto& [a, b, c] : implied) {
				add(facts, a, b, c);
			}
		}

		// A local assigned: what's known about it and its count, and paths through it.
		// Paths indexed by local, like items[i].count, which are about another element once it changes.
		void forget_indexed_by(Analysis& analysis, Facts& facts, const void* local) {
			forget(analysis, facts, [&](Term term) {
				auto indexes = analysis.indexed_by.find(term);
				return indexes != analysis.indexed_by.end()
					&& std::find(indexes->second.begin(), indexes->second.end(), local) != indexes->second.end();
			});
		}

		void forget_local(Analysis& analysis, Facts& facts, const void* local) {
			forget(analysis, facts, [&](Term term) {
				if (term == ZERO) {
					return false;
				}
				if (analysis.terms[term].local == local) {
					return true;
				}
				// A path indexed by it, like items[i].count when i changes
				auto indexes = analysis.indexed_by.find(term);
				return indexes != analysis.indexed_by.end()
					&& std::find(indexes->second.begin(), indexes->second.end(), local) != indexes->second.end();
			});
		}

		/*
		 * Whether memory can change a term at all: one read through a pointer, or a local whose address is taken, or one
		 * indexed by such a local, which a store may make another element.
		 */
		bool exposed(const Analysis& analysis, Term term) {
			const TermInfo& info = analysis.terms[term];
			if (info.through_pointer || (info.local != nullptr && analysis.address_taken.contains(info.local))) {
				return true;
			}
			auto indexes = analysis.indexed_by.find(term);
			if (indexes != analysis.indexed_by.end()) {
				for (const void* local : indexes->second) {
					if (analysis.address_taken.contains(local)) {
						return true;
					}
				}
			}
			return false;
		}

		// Whether what effects writes may change a term: a sum when either of its terms may change.
		bool may_change(const Analysis& analysis, Term term, const Effects& effects) {
			if (ZERO == term || effects.empty()) {
				return false;
			}
			if (TermKind::SUM == analysis.terms[term].kind) {
				auto parts = analysis.sums.find(term);
				return parts == analysis.sums.end() || may_change(analysis, parts->second.first, effects)
					|| may_change(analysis, parts->second.second, effects);
			}
			return exposed(analysis, term) && touches(effects, analysis.terms[term].footprint);
		}

		// Something wrote memory, or called a function that may have: what it may have changed is forgotten.
		void forget_memory(Analysis& analysis, Facts& facts, const Effects& effects) {
			if (effects.empty()) {
				return;
			}
			forget(analysis, facts, [&](Term term) { return may_change(analysis, term, effects); });
		}

		// x = x + by: what was known about x, moved by by.
		void shift(Analysis& analysis, Facts& facts, Term term, int64_t by) {
			// Counting an unsigned value down past zero wraps, and counting up past a bound may
			const bool wraps_down = by < 0 && analysis.terms[term].nonnegative && !proves(analysis, facts, ZERO, term, by);
			if (wraps_down || (by > 0 && !is_bounded(analysis, facts, term))) {
				forget(analysis, facts, [&](Term each) { return each == term; });
				return;
			}
			std::map<std::pair<Term, Term>, int64_t> moved;
			for (const auto& [pair, c] : facts.bounds) {
				const int64_t adjusted = pair.first == term ? c + by : pair.second == term ? c - by : c;
				moved[pair] = adjusted;
			}
			facts.bounds = std::move(moved);
			// A sum it's part of was what it was
			forget(analysis, facts, [&](Term each) {
				auto parts = analysis.sums.find(each);
				return parts != analysis.sums.end() && (parts->second.first == term || parts->second.second == term);
			});
		}

		// ---------------------------------------------------------------------------------------------
		// Constants

		ast::Node* definition_value(ast::Node* definition) {
			for (size_t i = 1; i < definition->children.size(); ++i) {
				ast::Node* child = definition->children[i];
				if (ast::NodeType::COLON == child->node_type || (ast::NodeType::IDENTIFIER == child->node_type && is_assign(child))) {
					return i + 1 < definition->children.size() ? definition->children[i + 1] : nullptr;
				}
			}
			return nullptr;
		}

		// An integer constant's value, from literals, casts, arithmetic and named constants, another package's too.
		std::optional<int64_t> constant_value(const CheckedBody* checked, const ast::Node* node, int depth) {
			if (node == nullptr || depth > 32) {
				return std::nullopt;
			}
			const ast::NodeType type = node->node_type;
			if (ast::NodeType::LITERAL == type) {
				int64_t value = 0;
				if (TokenType::LITERAL_INTEGER == node->value.type && parse_integer(text_of(node->value.value), value)) {
					return value;
				}
				return std::nullopt;
			}
			if (ast::NodeType::PAREN_GROUP == type && node->children.size() == 1) {
				return constant_value(checked, node->children[0], depth + 1);
			}
			if (ast::NodeType::UNARY_OPERATOR == type && TokenType::OPERATOR_MINUS == node->value.type && node->children.size() == 1) {
				auto operand = constant_value(checked, node->children[0], depth + 1);
				return operand.has_value() ? std::optional<int64_t>(-*operand) : std::nullopt;
			}
			if (ast::NodeType::CAST == type && node->children.size() == 2) {
				return constant_value(checked, node->children[1], depth + 1);
			}
			if (ast::NodeType::BINARY_OPERATOR == type && node->children.size() == 2) {
				auto left = constant_value(checked, node->children[0], depth + 1);
				auto right = constant_value(checked, node->children[1], depth + 1);
				if (!left.has_value() || !right.has_value()) {
					return std::nullopt;
				}
				const int64_t a = *left;
				const int64_t b = *right;
				const int64_t limit = int64_t{ 1 } << 61;
				if (std::abs(a) >= limit || std::abs(b) >= limit) {
					return std::nullopt;
				}
				const TokenType op = node->value.type;
				if (TokenType::OPERATOR_PLUS == op) {
					return a + b;
				}
				if (TokenType::OPERATOR_MINUS == op) {
					return a - b;
				}
				if (TokenType::OPERATOR_MULTIPLY == op && (a == 0 || std::abs(b) < limit / std::max<int64_t>(std::abs(a), 1))) {
					return a * b;
				}
				if (TokenType::OPERATOR_DIVIDE == op && b != 0) {
					return a / b;
				}
				if (TokenType::OPERATOR_LEFT_SHIFT == op && b >= 0 && b < 61 && a >= 0 && a < (limit >> b)) {
					return a << b;
				}
				if ((TokenType::OPERATOR_RIGHT_SHIFT_LOGICAL == op || TokenType::OPERATOR_RIGHT_SHIFT_ARITHMETIC == op) && b >= 0 && b < 63 && a >= 0) {
					return a >> b;
				}
				if (TokenType::SYM_AMPERSAND == op && a >= 0 && b >= 0) {
					return a & b;
				}
				if (TokenType::OPERATOR_BITWISE_OR == op && a >= 0 && b >= 0) {
					return a | b;
				}
				return std::nullopt;
			}
			if (ast::NodeType::IDENTIFIER == type && node->children.empty() && checked != nullptr) {
				auto iter = checked->nodes.find(node);
				if (iter == checked->nodes.end() || iter->second.declaration == nullptr) {
					return std::nullopt;
				}
				Declaration* declaration = iter->second.declaration;
				if (DeclarationKind::VALUE != declaration->kind || declaration->externally_initialized || declaration->node == nullptr) {
					return std::nullopt;
				}
				return constant_value(declaration->checked.get(), definition_value(declaration->node), depth + 1);
			}
			// Another package's, like slop_os.REGISTER_PC: package.Name, with no steps after it
			if (ast::NodeType::IDENTIFIER == type && !node->children.empty() && checked != nullptr) {
				auto iter = checked->heads.find(node);
				if (iter == checked->heads.end() || iter->second.declaration == nullptr || iter->second.next != node->children.size()) {
					return std::nullopt;
				}
				Declaration* declaration = iter->second.declaration;
				if (DeclarationKind::VALUE != declaration->kind || declaration->externally_initialized || declaration->node == nullptr) {
					return std::nullopt;
				}
				return constant_value(declaration->checked.get(), definition_value(declaration->node), depth + 1);
			}
			return std::nullopt;
		}

		/*
		 * Whether the compiler can work out what an integer constant's value is where constant_value can't read it: a call
		 * or #run, which running it gives, or a type's size, and arithmetic on those. Not anything else, like a cast from a
		 * float, which evaluating it would report as an error.
		 */
		bool is_computable(const CheckedBody* checked, const ast::Node* node, int depth) {
			if (node == nullptr || depth > 32) {
				return false;
			}
			const ast::NodeType type = node->node_type;
			if (ast::NodeType::DIRECTIVE == type) {
				return is_text(node->value.value, "#run") && !node->children.empty();
			}
			if (ast::NodeType::PAREN_GROUP == type && node->children.size() == 1) {
				return is_computable(checked, node->children[0], depth + 1);
			}
			if (ast::NodeType::UNARY_OPERATOR == type) {
				return TokenType::OPERATOR_MINUS == node->value.type && node->children.size() == 1
					&& is_computable(checked, node->children[0], depth + 1);
			}
			if (ast::NodeType::BINARY_OPERATOR == type) {
				return node->children.size() == 2 && is_computable(checked, node->children[0], depth + 1)
					&& is_computable(checked, node->children[1], depth + 1);
			}
			if (ast::NodeType::IDENTIFIER == type) {
				if (!node->children.empty() && ast::NodeType::PAREN_GROUP == node->children[0]->node_type
					&& (is_text(node->value.value, "size_of") || is_text(node->value.value, "align_of")
						|| is_text(node->value.value, "offset_of"))) {
					return true;
				}
				// Nothing was recorded for a value that names nothing
				if (checked == nullptr) {
					return false;
				}
				const auto& all = node->children.empty() ? checked->nodes : checked->heads;
				auto iter = all.find(node);
				if (iter != all.end() && iter->second.declaration != nullptr && DeclarationKind::VALUE == iter->second.declaration->kind
					&& (node->children.empty() || iter->second.next == node->children.size())
					&& !iter->second.declaration->externally_initialized && iter->second.declaration->node != nullptr) {
					Declaration* declaration = iter->second.declaration;
					ast::Node* value = definition_value(declaration->node);
					return constant_value(declaration->checked.get(), value, depth + 1).has_value()
						|| is_computable(declaration->checked.get(), value, depth + 1);
				}
				auto whole = checked->nodes.find(node);
				return whole != checked->nodes.end() && whole->second.called != nullptr;
			}
			return constant_value(checked, node, depth + 1).has_value();
		}

		/*
		 * A named integer constant's value: as it's written, or as compile-time code gave it (CheckedBody::
		 * computed_constants). One that has to be computed and hasn't been is added to those wanted.
		 */
		std::optional<int64_t> named_constant(Analysis& analysis, const CheckedNode& found) {
			Declaration* declaration = found.declaration;
			if (declaration == nullptr || DeclarationKind::VALUE != declaration->kind || declaration->externally_initialized
				|| declaration->node == nullptr
				|| !(is_variant(found.type, TypeInfoVariant::INTEGER) || ValueKind::UNTYPED_INTEGER == found.kind)) {
				return std::nullopt;
			}
			ast::Node* value = definition_value(declaration->node);
			if (value == nullptr) {
				return std::nullopt;
			}
			if (auto written = constant_value(declaration->checked.get(), value, 0)) {
				return written;
			}
			const int64_t limit = int64_t{ 1 } << 61;
			auto computed = analysis.checked.computed_constants.find(declaration);
			if (computed != analysis.checked.computed_constants.end()) {
				const bool usable = std::abs(computed->second) < limit && (computed->second >= 0 || !is_unsigned(found.type));
				return usable ? std::optional<int64_t>(computed->second) : std::nullopt;
			}
			if (analysis.wanted != nullptr && is_computable(declaration->checked.get(), value, 0)
				&& std::find(analysis.wanted->begin(), analysis.wanted->end(), declaration) == analysis.wanted->end()) {
				analysis.wanted->push_back(declaration);
			}
			return std::nullopt;
		}

		// ---------------------------------------------------------------------------------------------
		// Expressions

		/*
		 * What a chain is so far: its type, and the count of what it is if that's known: a static
		 * array's, or a term for a local's or a path's. path is how the chain's local is reached.
		 */
		struct Chain {
			TypeInfo* type = nullptr;
			ValueKind kind = ValueKind::NOTHING;
			const void* local = nullptr;
			std::string path;
			// Whether it went through a call, or an element at an index that isn't a constant or a local, after which there's no path
			bool pathless = false;
			// The locals its path's indexes are (Analysis::indexed_by)
			std::vector<const void*> indexed_by;
			// What its count is, when that's known another way: a slice's, or view_of's
			std::optional<Value> count;
			Value value;
			bool never_returns = false;
			// For a struct's field with #at_most, what it's at most, which a store to it must keep
			std::optional<int64_t> at_most;
			/*
			 * For an element at an index that isn't a constant or a local, which has no path: the path of the array it's
			 * in, and its local, as a store to it, its index proven, writes nothing outside that array
			 */
			std::string within = {};
			const void* within_local = nullptr;
			// What memory its path reads (Footprint); none when it has no path, or what it reads isn't known
			std::optional<Footprint> footprint = {};
		};

		// A chain's footprint, through the pointer it is, to what that points to; none for a pointer to what isn't known.
		void enter_pointee(std::optional<Footprint>& footprint, TypeInfo const* pointer) {
			TypeInfo const* type = base(pointer);
			TypeInfo const* pointee = type != nullptr && TypeInfoVariant::POINTER == type->variant
				? static_cast<TypeInfoPointer const*>(type)->base_type : nullptr;
			if (footprint.has_value() && pointee != nullptr) {
				enter(*footprint, pointee);
			}
			else {
				footprint.reset();
			}
		}

		// A footprint and one more step, as a count's or a member's read is; none if the footprint's unknown.
		std::optional<Footprint> stepped(const std::optional<Footprint>& footprint, const std::string& step, TypeInfo const* part) {
			if (!footprint.has_value() || part == nullptr) {
				return std::nullopt;
			}
			Footprint result = *footprint;
			step_into(result, step, part);
			return result;
		}

		Value evaluate(Analysis& analysis, Facts& facts, ast::Node* node);
		void walk_statement(Analysis& analysis, Facts& facts, ast::Node* statement);
		void walk_block(Analysis& analysis, Facts& facts, ast::Node* block);
		std::pair<Facts, Facts> condition(Analysis& analysis, const Facts& facts, ast::Node* node);
		std::optional<Facts> guarded(Analysis& analysis, const Facts& facts, ast::Node* node);
		Value float_cast(const Analysis& analysis, ast::Node* operand, TypeInfo const* target);
		void note_divisor(Analysis& analysis, const Facts& facts, const ast::Node* where, const Value& divisor, TypeInfo const* type);
		void call_result(Analysis& analysis, const Facts& facts, const CheckedNode* found, const ast::Node* paren,
			const std::vector<ast::Node*>& arguments, const Effects& effects, Value& result);
		std::optional<Value> call_count(Analysis& analysis, Facts& facts, const Facts& before, const CheckedNode* found,
			const ast::Node* paren, const std::vector<ast::Node*>& arguments, const Effects& effects);

		// The term for a path from a chain's local, remembering the locals its indexes are, and what memory it reads.
		Term path_term(Analysis& analysis, const Chain& chain, const std::string& path, bool nonnegative,
			const std::optional<Footprint>& footprint) {

			const Term term = term_for(analysis, TermKind::PATH, chain.local, path, nonnegative);
			if (footprint.has_value() && !analysis.terms[term].footprint.has_value()) {
				analysis.terms[term].footprint = footprint;
			}
			if (!chain.indexed_by.empty()) {
				std::vector<const void*>& indexes = analysis.indexed_by[term];
				for (const void* local : chain.indexed_by) {
					if (std::find(indexes.begin(), indexes.end(), local) == indexes.end()) {
						indexes.push_back(local);
					}
				}
			}
			return term;
		}

		// The count of what a chain is, as a value: a constant, a term, or unknown.
		Value count_of(Analysis& analysis, const Chain& chain) {
			if (auto fixed = static_count(chain.type)) {
				return constant(*fixed);
			}
			if (chain.count.has_value()) {
				return *chain.count;
			}
			if (chain.local == nullptr || chain.pathless) {
				return Value{};
			}
			// The count of the view, dynamic array or string the chain is
			const std::optional<Footprint> footprint = stepped(chain.footprint, "hdr.count", BUILTIN_usize);
			if (chain.path.empty()) {
				const Term term = term_for(analysis, TermKind::COUNT, chain.local, "", true);
				if (footprint.has_value() && !analysis.terms[term].footprint.has_value()) {
					analysis.terms[term].footprint = footprint;
				}
				return of_term(term);
			}
			return of_term(path_term(analysis, chain, chain.path, true, footprint));
		}

		// Whether value <= limit - 1 and 0 <= value, for value and limit as known.
		bool below(Analysis& analysis, const Facts& facts, const Value& value, const Value& limit, int64_t slack) {
			if (!facts.reachable) {
				return true;
			}
			// value - limit <= slack, for the most value can be and the least limit can be
			if (value.known && limit.known) {
				return proves(analysis, facts, value.term, limit.term, limit.offset - value.offset - value.spread + slack);
			}
			if (!value.known && value.at_most.has_value() && limit.known
				&& proves(analysis, facts, ZERO, limit.term, limit.offset - *value.at_most + slack)) {
				// limit >= at_most - slack: 0 - limit.term <= limit.offset - at_most + slack
				return true;
			}
			if (!value.known && value.at_most_term.has_value() && limit.known) {
				// term + offset - limit <= slack
				return proves(analysis, facts, value.at_most_term->first, limit.term,
					limit.offset - value.at_most_term->second + slack);
			}
			// A constant against what's only bounded above but isn't negative, like 0 against count % 1001
			if (value.known && ZERO == value.term && !limit.known && limit.nonnegative && value.offset + value.spread <= slack) {
				return true;
			}
			return false;
		}

		bool at_least_zero(Analysis& analysis, const Facts& facts, const Value& value) {
			if (!facts.reachable) {
				return true;
			}
			if (value.known) {
				// 0 - term <= offset
				return proves(analysis, facts, ZERO, value.term, value.offset);
			}
			return value.nonnegative;
		}

		// A value as its sum term, for a sum of two terms, or itself.
		Value as_sum(const Value& value) {
			return value.sum.has_value() ? of_term(*value.sum) : value;
		}

		// The terms a value is, or is bounded by: its term, its sum's and that sum's two, and the term it's at most.
		std::vector<Term> terms_of(const Analysis& analysis, const Value& value) {
			std::vector<Term> terms;
			if (value.known && value.term != ZERO) {
				terms.push_back(value.term);
			}
			if (value.sum.has_value()) {
				terms.push_back(*value.sum);
				if (auto parts = analysis.sums.find(*value.sum); parts != analysis.sums.end()) {
					terms.push_back(parts->second.first);
					terms.push_back(parts->second.second);
				}
			}
			if (value.at_most_term.has_value()) {
				terms.push_back(value.at_most_term->first);
			}
			return terms;
		}

		/*
		 * For what isn't proven, each call that left nothing known of a value it needed (Facts::forgotten), as a note on
		 * the error: "; what was known of the index was forgotten by the call to grow on line 12, ...". Values are
		 * named by what they are to the error, like "the count", given with each; empty when no call did.
		 */
		std::string forgotten_note(const Analysis& analysis, const Facts& facts,
			const std::vector<std::pair<std::string_view, const Value*>>& values) {

			// Each call, in the order first met, with the values it forgot
			std::vector<std::pair<ForgottenBy, std::vector<std::string_view>>> calls;
			for (const auto& [name, value] : values) {
				for (Term term : terms_of(analysis, *value)) {
					auto found = facts.forgotten.find(term);
					if (found == facts.forgotten.end()) {
						continue;
					}
					auto call = std::find_if(calls.begin(), calls.end(),
						[&](const auto& each) { return each.first.call == found->second.call; });
					if (call == calls.end()) {
						calls.emplace_back(found->second, std::vector<std::string_view>{});
						call = calls.end() - 1;
					}
					if (std::find(call->second.begin(), call->second.end(), name) == call->second.end()) {
						call->second.push_back(name);
					}
				}
			}
			std::string note;
			for (const auto& [by, names] : calls) {
				std::string named;
				for (size_t i = 0; i < names.size(); ++i) {
					named += i == 0 ? "" : i + 1 == names.size() ? " and " : ", ";
					named += names[i];
				}
				const std::string call = by.callee != nullptr ? std::format("the call to {}", text_of(by.callee->name))
					: std::string("the call");
				note += std::format("; what was known of {} was forgotten by {} on line {}, which may write {} "
					"(docs/types.md, What a Call Keeps)", named, call, by.call->value.line_number,
					names.size() == 1 ? "it" : "them");
			}
			return note;
		}

		// The note, where an error's reported (report): nothing while that's quiet or silent.
		std::string shown_note(const Analysis& analysis, const Facts& facts,
			const std::vector<std::pair<std::string_view, const Value*>>& values) {

			return analysis.quiet == 0 && !analysis.silent ? forgotten_note(analysis, facts, values) : std::string();
		}

		void check_index(Analysis& analysis, const Facts& facts, const Chain& collection, ast::Node* index, const Value& value) {
			const Value count = count_of(analysis, collection);
			// What's known of a sum, like at + i, as itself, if what's known of its terms doesn't do
			const auto fits = [&](const Value& each) {
				return at_least_zero(analysis, facts, each) && below(analysis, facts, each, count, -1);
			};
			if (!fits(value) && !(value.sum.has_value() && fits(as_sum(value)))) {
				report(analysis, index, "this index isn't proven to be in bounds: check it against the count first, "
					"or loop over the elements (docs/types.md, Bounds Checking)"
					+ shown_note(analysis, facts, { { "the index", &value }, { "the count", &count } }));
			}
		}

		// Checks a slice's bounds, and gives its count when that's a known value.
		std::optional<Value> check_slice(Analysis& analysis, Facts& facts, const Chain& collection, ast::Node* index) {
			const Value count = count_of(analysis, collection);
			Value low = constant(0);
			Value high = count;
			bool inclusive = false;
			if (is_range(index) && index->children.size() == 2) {
				inclusive = TokenType::OPERATOR_RANGE_INCLUSIVE == index->value.type;
				if (ast::NodeType::RANGE_ARRAY != index->children[0]->node_type) {
					low = evaluate(analysis, facts, index->children[0]);
				}
				if (ast::NodeType::RANGE_ARRAY != index->children[1]->node_type) {
					high = evaluate(analysis, facts, index->children[1]);
					if (inclusive && high.known) {
						high.offset += 1;
					}
					else if (inclusive) {
						high = Value{};
					}
				}
			}
			// 0 <= low <= high <= count, with a sum as itself, if what's known of its terms doesn't do
			const auto holds = [&](const Value& from, const Value& to) {
				return at_least_zero(analysis, facts, from) && below(analysis, facts, from, to, 0) && below(analysis, facts, to, count, 0);
			};
			const bool fits = holds(low, high) || holds(as_sum(low), high) || holds(low, as_sum(high)) || holds(as_sum(low), as_sum(high));
			if (!fits) {
				report(analysis, index, "this slice isn't proven to be in bounds: its start must be at least 0, at most its end, "
					"and its end at most the count (docs/types.md, Bounds Checking)"
					+ shown_note(analysis, facts, { { "the start", &low }, { "the end", &high }, { "the count", &count } }));
			}
			if (high.known && low.known && ZERO == low.term && 0 == high.spread) {
				Value sliced = high;
				sliced.offset -= low.offset;
				return sliced;
			}
			// From the same term to it plus a constant, as [at..<at + 4] is: that constant
			if (high.known && low.known && high.term == low.term && 0 == high.spread && 0 == low.spread) {
				return constant(high.offset - low.offset);
			}
			return std::nullopt;
		}

		Chain evaluate_name(Analysis& analysis, const CheckedNode* found) {
			Chain chain;
			if (found == nullptr || ValueKind::POISONED == found->kind) {
				chain.pathless = true;
				return chain;
			}
			chain.kind = found->kind;
			// An untyped string, like a constant's, is indexed as a string, so its indexes are proven as one's are
			chain.type = type_as_indexed(*found);
			// A value from an instance's generic list is a constant
			auto generic_constant = analysis.checked.generic_constants.find(found->local);
			if (found->local != nullptr && generic_constant != analysis.checked.generic_constants.end()) {
				chain.pathless = true;
				if (ConstantValue::Kind::INTEGER == generic_constant->second.kind) {
					chain.value = constant(generic_constant->second.integer);
				}
				return chain;
			}
			if (found->local != nullptr) {
				chain.local = found->local;
				// A local whose address is taken is memory a pointer may reach, whatever's read from it
				if (chain.type != nullptr) {
					chain.footprint = Footprint{};
					if (analysis.address_taken.contains(found->local)) {
						enter(*chain.footprint, chain.type);
					}
				}
				if (is_variant(found->type, TypeInfoVariant::INTEGER) || (found->type == nullptr && ValueKind::UNTYPED_INTEGER == found->kind)) {
					// One a defer assigns is whatever its type allows, a term of its own each time it's read
					chain.value = analysis.deferred_writes.contains(found->local)
						? of_term(bounded_by_type(analysis, term_for(analysis, TermKind::LOCAL, found->local,
							std::format("#read{}", analysis.unknown_reads++), is_unsigned(found->type)), found->type))
						: of_term(local_term(analysis, found->local, found->type));
				}
				return chain;
			}
			chain.pathless = true;
			if (auto value = named_constant(analysis, *found)) {
				chain.value = constant(*value);
			}
			// A constant string's count is its literal's length
			Declaration* declaration = found->declaration;
			if (declaration != nullptr && DeclarationKind::VALUE == declaration->kind && declaration->node != nullptr
				&& is_variant(chain.type, TypeInfoVariant::STRING)) {
				ast::Node* value = definition_value(declaration->node);
				if (value != nullptr && ast::NodeType::LITERAL == value->node_type && TokenType::LITERAL_STRING == value->value.type) {
					chain.count = constant(static_cast<int64_t>(ast::string_value(value).size()));
				}
			}
			return chain;
		}

		std::vector<Value> evaluate_arguments(Analysis& analysis, Facts& facts, const std::vector<ast::Node*>& arguments) {
			std::vector<Value> values;
			for (ast::Node* argument : arguments) {
				if (ast::NodeType::BINARY_OPERATOR == argument->node_type && is_assign(argument) && argument->children.size() == 2) {
					values.push_back(evaluate(analysis, facts, argument->children[1]));
				}
				else {
					values.push_back(evaluate(analysis, facts, argument));
				}
			}
			return values;
		}

		bool is_runtime_assert(const CheckedNode* found) {
			Declaration* called = found != nullptr ? found->called_declaration : nullptr;
			return called != nullptr && is_text(called->name, "assert") && called->package_path != nullptr
				&& std::string_view(*called->package_path).ends_with("runtime");
		}

		/*
		 * What a store to target writes (docs/types.md, What a Call Keeps), by its last step: a member or an element, that
		 * part of whatever has it; through a pointer, or a name that isn't a local, like a global, an object of its type,
		 * wherever one is. A part inside a #union's member, since the last pointer, is in its other members' bytes too.
		 * Nothing for a local itself; anything when its steps aren't known.
		 */
		/*
		 * Where a chain's steps start: after a cast's type and value, like ^ in cast[ptr[mut T]](p)^, or after its name,
		 * as checking left it in its head. Past the end for a chain with no steps.
		 */
		size_t first_step(const ast::Node* chain, const CheckedNode& head) {
			if (ast::NodeType::CAST == chain->node_type) {
				const bool automatic = TokenType::KEYWORD_AUTO_CAST == chain->value.type || TokenType::SYM_LPAREN == chain->value.type;
				return automatic ? 1 : 2;
			}
			return head.next;
		}

		/*
		 * An expression's type, a chain's or a cast's after all its steps; null when checking left none. With before, also
		 * the type its last step is taken from, and with last_member, that step's member name when it's one, like data in
		 * view.data; both null otherwise.
		 */
		TypeInfo const* value_type(const CheckedBody& checked, const ast::Node* node, TypeInfo const** before = nullptr,
			const ast::Node** last_member = nullptr) {

			if (before != nullptr) {
				*before = nullptr;
			}
			if (last_member != nullptr) {
				*last_member = nullptr;
			}
			auto found_of = [&](const ast::Node* key) -> const CheckedNode* {
				auto iter = checked.nodes.find(key);
				return iter == checked.nodes.end() ? nullptr : &iter->second;
			};
			auto head = checked.heads.find(node);
			const bool chain = ast::NodeType::IDENTIFIER == node->node_type || ast::NodeType::CAST == node->node_type;
			if (!chain || head == checked.heads.end() || node->children.empty()) {
				const CheckedNode* found = found_of(node);
				return found != nullptr ? found->type : head != checked.heads.end() ? head->second.type : nullptr;
			}
			const size_t start = first_step(node, head->second);
			TypeInfo const* type = head->second.type;
			for (size_t i = start; i < node->children.size(); ++i) {
				ast::Node* child = node->children[i];
				ast::Node* name = nullptr;
				while (i + 1 < node->children.size() && !is_postfix_marker(node->children[i + 1])) {
					++i;
					if (name == nullptr) {
						name = node->children[i];
					}
				}
				const CheckedNode* step = found_of(ast::NodeType::DOT_ACCESS == child->node_type && name != nullptr ? name : child);
				if (before != nullptr) {
					*before = type;
				}
				if (last_member != nullptr) {
					*last_member = ast::NodeType::DOT_ACCESS == child->node_type ? name : nullptr;
				}
				type = step != nullptr ? step->type : nullptr;
			}
			return type;
		}

		/*
		 * What a pointer points to, of the value given an intrinsic as a mut rawptr: what it was cast from, a pointer's
		 * base, or a view's, dynamic array's or string's elements for its data, which is typed rawptr; null when it isn't
		 * known.
		 */
		TypeInfo const* pointee_of(const CheckedBody& checked, const ast::Node* argument) {
			TypeInfo const* before = nullptr;
			const ast::Node* member = nullptr;
			TypeInfo const* type = base(value_type(checked, argument, &before, &member));
			// A typed pointer's base; a rawptr's isn't known, but a view's data is its elements
			if (type != nullptr && TypeInfoVariant::POINTER == type->variant && static_cast<TypeInfoPointer const*>(type)->base_type != nullptr) {
				return static_cast<TypeInfoPointer const*>(type)->base_type;
			}
			before = base(before);
			if (before != nullptr && TypeInfoVariant::POINTER == before->variant) {
				before = base(static_cast<TypeInfoPointer const*>(before)->base_type);
			}
			if (member == nullptr || before == nullptr || !is_text(member->value.value, "data")) {
				return nullptr;
			}
			if (TypeInfoVariant::ARRAY == before->variant && ArrayType::STATIC != static_cast<TypeInfoArray const*>(before)->array_type) {
				return static_cast<TypeInfoArray const*>(before)->element_type;
			}
			if (TypeInfoVariant::STRING == before->variant) {
				return builtin_type("u8");
			}
			return nullptr;
		}

		Effects store_effects(const CheckedBody& checked, ast::Node* target) {
			auto found_of = [&](const ast::Node* node) -> const CheckedNode* {
				auto iter = checked.nodes.find(node);
				return iter == checked.nodes.end() ? nullptr : &iter->second;
			};
			auto head = checked.heads.find(target);
			const CheckedNode* root = head != checked.heads.end() ? &head->second : found_of(target);
			Effects effects;
			if (root == nullptr) {
				return writes_everything();
			}
			if (target->children.empty()) {
				if (root->local == nullptr) {
					store_object(effects, root->type);
				}
				return effects;
			}
			if (head == checked.heads.end() || first_step(target, head->second) >= target->children.size()) {
				return writes_everything();
			}
			TypeInfo const* container = root->type;
			// The #union members what's stored is in, in place, since the last pointer
			std::vector<std::string> unions;
			for (size_t i = first_step(target, head->second); i < target->children.size(); ++i) {
				ast::Node* child = target->children[i];
				std::vector<ast::Node*> arguments;
				while (i + 1 < target->children.size() && !is_postfix_marker(target->children[i + 1])) {
					arguments.push_back(target->children[++i]);
				}
				const bool last = i + 1 >= target->children.size();
				const ast::NodeType type = child->node_type;
				ast::Node* where = ast::NodeType::DOT_ACCESS == type && !arguments.empty() ? arguments[0] : child;
				const CheckedNode* step = found_of(where);
				if (step == nullptr || step->type == nullptr) {
					return writes_everything();
				}
				// A call's result, a value of its own, not a part of what came before
				if (ast::NodeType::DOT_ACCESS != type && ast::NodeType::ARRAY_DIMENSION != type && ast::NodeType::UNARY_OPERATOR != type) {
					if (last) {
						return writes_everything();
					}
					unions.clear();
					container = step->type;
					continue;
				}
				// What it's a part of: through a pointer, what that points to, which may be anywhere
				TypeInfo const* holder = base(container);
				if (holder != nullptr && TypeInfoVariant::POINTER == holder->variant
					&& (ast::NodeType::DOT_ACCESS == type || ast::NodeType::ARRAY_DIMENSION == type)) {
					holder = base(static_cast<TypeInfoPointer const*>(holder)->base_type);
					unions.clear();
				}
				if (holder == nullptr) {
					return writes_everything();
				}
				if (ast::NodeType::DOT_ACCESS == type && !arguments.empty()) {
					Footprint member;
					if (is_header(holder)) {
						if (last) {
							store_part(effects, "hdr." + text_of(arguments[0]->value.value), step->type);
						}
					}
					else if (member_steps(holder, arguments[0]->value.value, member) && !member.steps.empty()) {
						for (const std::string& key : member.steps) {
							if (key.ends_with(".*")) {
								unions.push_back(key);
							}
						}
						if (last) {
							store_part(effects, member.steps.back(), step->type);
						}
					}
					else if (last) {
						// A part of what isn't a struct, like a vector's lane: part of an object of its type
						store_object(effects, holder);
					}
					else {
						return writes_everything();
					}
				}
				else if (ast::NodeType::ARRAY_DIMENSION == type) {
					// A view's, a dynamic array's or a string's elements are elsewhere, through its pointer
					if (is_header(holder)) {
						unions.clear();
					}
					if (last && (TypeInfoVariant::ARRAY == holder->variant || TypeInfoVariant::STRING == holder->variant)) {
						store_part(effects, "elem:" + type_key(step->type), step->type);
					}
					else if (last) {
						// A matrix's element, in place
						store_object(effects, holder);
					}
				}
				else if (ast::NodeType::UNARY_OPERATOR == type) {
					unions.clear();
					if (last) {
						store_object(effects, step->type);
					}
				}
				else if (last) {
					return writes_everything();
				}
				else {
					unions.clear();
				}
				container = step->type;
			}
			effects.steps.insert(unions.begin(), unions.end());
			return effects;
		}

		// Whether a function is one of the intrinsics package's, which has no body: the compiler's own.
		bool is_intrinsic(const Declaration* declaration) {
			const Declaration* written = declaration != nullptr && declaration->generic != nullptr ? declaration->generic : declaration;
			return written != nullptr && written->package_path != nullptr && is_base_package(written->package_path)
				&& std::string_view(*written->package_path).ends_with("intrinsics");
		}

		/*
		 * What an intrinsic may write: what its signature lets it, an object of what each mutable pointer points to, and
		 * the elements of each mutable view; for one given a mut rawptr, like mem_copy, what the argument's type was before
		 * it was cast to that, and anything if that isn't known. One that switches fibers, or orders memory between
		 * threads, may write anything.
		 */
		Effects intrinsic_effects(const CheckedBody& checked, const Declaration* declaration, TypeInfoFunction const* type,
			const std::vector<ast::Node*>& arguments) {

			const Declaration* written = declaration->generic != nullptr ? declaration->generic : declaration;
			const std::string_view name = written->name != nullptr ? std::string_view(*written->name) : std::string_view();
			if (name.starts_with("fiber_") || name.ends_with("carrier") || name == "morestack" || name.find("fence") != std::string_view::npos) {
				return writes_everything();
			}
			Effects effects;
			for (size_t k = 0; k < type->input.size(); ++k) {
				TypeInfo const* input = base(type->input[k].type);
				if (input == nullptr) {
					return writes_everything();
				}
				if (TypeInfoVariant::POINTER == input->variant) {
					auto pointer = static_cast<TypeInfoPointer const*>(input);
					if (!pointer->is_mutable) {
						continue;
					}
					if (pointer->base_type != nullptr) {
						/*
						 * &place.field, like interlocked_exchange_add_u64(&failing.allocations, 1): what a store to that
						 * place writes, a field of its struct; any value of the pointee's type otherwise
						 */
						ast::Node* argument = k < arguments.size() ? arguments[k] : nullptr;
						if (argument != nullptr && ast::NodeType::BINARY_OPERATOR == argument->node_type && is_assign(argument)
							&& argument->children.size() == 2) {
							argument = argument->children[1];
						}
						if (argument != nullptr && ast::NodeType::UNARY_OPERATOR == argument->node_type
							&& TokenType::SYM_AMPERSAND == argument->value.type && argument->children.size() == 1
							&& !argument->children[0]->children.empty()) {
							effects.merge(store_effects(checked, argument->children[0]));
							continue;
						}
						store_object(effects, pointer->base_type);
						continue;
					}
					// A mut rawptr: what it was cast from, elements of what that points to
					ast::Node* argument = k < arguments.size() ? arguments[k] : nullptr;
					if (argument != nullptr && ast::NodeType::BINARY_OPERATOR == argument->node_type && is_assign(argument)
						&& argument->children.size() == 2) {
						argument = argument->children[1];
					}
					while (argument != nullptr && ast::NodeType::CAST == argument->node_type && argument->children.size() == 2) {
						argument = argument->children[1];
					}
					TypeInfo const* pointee = argument != nullptr ? pointee_of(checked, argument) : nullptr;
					if (pointee == nullptr) {
						return writes_everything();
					}
					store_object(effects, pointee);
					store_part(effects, "elem:" + type_key(pointee), pointee);
				}
				else if (TypeInfoVariant::ARRAY == input->variant
					&& ArrayType::STATIC != static_cast<TypeInfoArray const*>(input)->array_type) {
					auto view = static_cast<TypeInfoArray const*>(input);
					if (view->is_mutable && view->element_type != nullptr) {
						store_part(effects, "elem:" + type_key(view->element_type), view->element_type);
					}
				}
			}
			return effects;
		}

		/*
		 * What a call may write (docs/types.md, What a Call Keeps): runtime.assert nothing, as it only returns when its
		 * condition holds; one that never returns, nothing anything after it sees; a function with a checked body, what
		 * effects says it writes, its own calls' included, once every body's checked (check_pending_bounds); an intrinsic,
		 * what intrinsic_effects says; through a function value, what any function that may be one of its type writes
		 * (FunctionValues); and anything else, like a foreign function, anything.
		 */
		Effects call_effects(const CheckedBody& checked, const CheckedNode* found, const std::vector<ast::Node*>& arguments,
			const KnownEffects* effects) {

			if (found == nullptr || found->called == nullptr) {
				return writes_everything();
			}
			if (is_runtime_assert(found) || found->called->never_returns) {
				return Effects{};
			}
			const Declaration* declaration = found->called_declaration;
			// Through a function value: what any function that may be one of its type writes
			if (declaration == nullptr) {
				if (effects != nullptr) {
					if (auto known = effects->values.find(function_identity(found->called)); known != effects->values.end()) {
						return known->second;
					}
				}
				return writes_everything();
			}
			if (effects != nullptr) {
				if (auto known = effects->functions.find(declaration); known != effects->functions.end()) {
					return known->second.all;
				}
			}
			if (is_intrinsic(declaration)) {
				return intrinsic_effects(checked, declaration, found->called, arguments);
			}
			// A function trusted to write nothing the program holds values in
			if (declaration->writes_nothing) {
				return Effects{};
			}
			return writes_everything();
		}

		/*
		 * What a call may write, as call_effects says, with what a function with a checked body writes through its pointer
		 * parameters kept apart (CallWrites); all of it by type for any other call.
		 */
		CallWrites call_writes(const CheckedBody& checked, const CheckedNode* found, const std::vector<ast::Node*>& arguments,
			const KnownEffects* effects) {

			if (effects != nullptr && found != nullptr && found->called != nullptr && found->called_declaration != nullptr
				&& !is_runtime_assert(found) && !found->called->never_returns) {
				if (auto known = effects->functions.find(found->called_declaration); known != effects->functions.end()) {
					return known->second;
				}
			}
			return written_by_type(call_effects(checked, found, arguments, effects));
		}

		void compare(Analysis& analysis, Facts& facts, TokenType op, const Value& left, const Value& right);

		/*
		 * Whether a call is base's own min or max of two values, or clamp of three, given in order: not a package's own
		 * function of the same name, which may do anything.
		 */
		bool is_builtin_choice(const Declaration* called, const std::vector<ast::Node*>& arguments, const std::vector<Value>& values) {
			if (called == nullptr || called->package_path != builtin_package()) {
				return false;
			}
			for (const ast::Node* argument : arguments) {
				if (ast::NodeType::BINARY_OPERATOR == argument->node_type && is_assign(argument)) {
					return false;
				}
			}
			return ((is_text(called->name, "min") || is_text(called->name, "max")) && values.size() == 2)
				|| (is_text(called->name, "clamp") && values.size() == 3);
		}

		/*
		 * min(a, b), max(a, b) and clamp(value, low, high), as the ifs in their bodies (base/builtin/numbers.hsc): a term of
		 * their own, which each case says is the value it picks, knowing the comparison that picked it, joined after. So
		 * min(n, buffer.count) is at most buffer.count, as if n < buffer.count { n } else { buffer.count } is. Each call is
		 * a value of its own, what was known of an earlier one forgotten.
		 */
		Value choose(Analysis& analysis, Facts& facts, const Declaration* called, const ast::Node* call, TypeInfo const* type,
			const std::vector<Value>& values) {

			const Term result = bounded_by_type(analysis,
				term_for(analysis, TermKind::LOCAL, call, std::string(std::string_view(*called->name)), is_unsigned(type)), type);
			forget_local(analysis, facts, call);
			// op holds of left and right: the result is picked
			auto picked = [&](const Facts& before, TokenType op, const Value& left, const Value& right, const Value& value) {
				Facts after = before;
				compare(analysis, after, op, left, right);
				add_value_equal(analysis, after, result, value);
				return after;
			};
			if (is_text(called->name, "min")) {
				// if b < a { b } else { a }
				facts = join(analysis, picked(facts, TokenType::SYM_LT, values[1], values[0], values[1]),
					picked(facts, TokenType::OPERATOR_GREATER_THAN_OR_EQUAL, values[1], values[0], values[0]));
			}
			else if (is_text(called->name, "max")) {
				// if a < b { b } else { a }
				facts = join(analysis, picked(facts, TokenType::SYM_LT, values[0], values[1], values[1]),
					picked(facts, TokenType::OPERATOR_GREATER_THAN_OR_EQUAL, values[0], values[1], values[0]));
			}
			else {
				// if value < low { low } else if high < value { high } else { value }
				const Value& value = values[0];
				const Value& low = values[1];
				const Value& high = values[2];
				Facts above_low = facts;
				compare(analysis, above_low, TokenType::OPERATOR_GREATER_THAN_OR_EQUAL, value, low);
				facts = join(analysis, picked(facts, TokenType::SYM_LT, value, low, low),
					join(analysis, picked(above_low, TokenType::SYM_LT, high, value, high),
						picked(above_low, TokenType::OPERATOR_GREATER_THAN_OR_EQUAL, high, value, value)));
			}
			// Whichever it picks, min is at most each value and max at least each, even beside one that isn't known
			for (const Value& value : values) {
				if (value.known && is_text(called->name, "min")) {
					add(facts, result, value.term, value.offset + value.spread);
				}
				else if (value.known && is_text(called->name, "max")) {
					add(facts, value.term, result, -value.offset);
				}
			}
			return of_term(result);
		}

		/*
		 * A call to one of base's functions that change a dynamic array's count by a known amount (base/runtime/array.hsc):
		 * array_add and array_insert add one, array_remove and array_remove_fast take one away, array_reset and array_free
		 * leave none, array_resize leaves what it's given, and array_reserve keeps it. Each still writes what its body
		 * may (call_effects), so this says only what the count is after, as a term of the call's own, made before what the
		 * call writes is forgotten (array_count_after). None for any other call, or an array whose count isn't a term.
		 */
		Chain evaluate_chain(Analysis& analysis, Facts& facts, ast::Node* node);

		struct CountChange {
			Term after;
			Value count;
		};

		std::optional<CountChange> array_count_before(Analysis& analysis, Facts& facts, const CheckedNode* found,
			const ast::Node* paren, const std::vector<ast::Node*>& arguments, const std::vector<Value>& values) {

			const Declaration* called = found != nullptr ? found->called_declaration : nullptr;
			if (called != nullptr && called->generic != nullptr) {
				called = called->generic;
			}
			if (called == nullptr || called->package_path == nullptr || !is_base_package(called->package_path)
				|| !std::string_view(*called->package_path).ends_with("runtime") || arguments.empty() || values.empty()) {
				return std::nullopt;
			}
			for (const ast::Node* argument : arguments) {
				if (ast::NodeType::BINARY_OPERATOR == argument->node_type && is_assign(argument)) {
					return std::nullopt;
				}
			}
			int64_t delta = 0;
			std::optional<Value> fixed;
			if (is_text(called->name, "array_add") || is_text(called->name, "array_insert")) {
				delta = 1;
			}
			else if (is_text(called->name, "array_remove") || is_text(called->name, "array_remove_fast")) {
				delta = -1;
			}
			else if (is_text(called->name, "array_reset") || is_text(called->name, "array_free")) {
				fixed = constant(0);
			}
			else if (is_text(called->name, "array_resize") && values.size() >= 2) {
				fixed = values[1];
			}
			else if (!is_text(called->name, "array_reserve")) {
				return std::nullopt;
			}
			// The array: &array, or a pointer to one
			Facts reading = facts;
			ast::Node* given = arguments[0];
			Chain array;
			if (ast::NodeType::UNARY_OPERATOR == given->node_type && TokenType::SYM_AMPERSAND == given->value.type
				&& given->children.size() == 1) {
				array = evaluate_chain(analysis, reading, given->children[0]);
			}
			else if (ast::NodeType::IDENTIFIER == given->node_type) {
				array = evaluate_chain(analysis, reading, given);
				if (!is_variant(array.type, TypeInfoVariant::POINTER) || array.local == nullptr || array.pathless) {
					return std::nullopt;
				}
				enter_pointee(array.footprint, array.type);
				array.type = static_cast<TypeInfoPointer const*>(base(array.type))->base_type;
				array.path += "^";
			}
			else {
				return std::nullopt;
			}
			TypeInfo const* held = base(array.type);
			if (held == nullptr || TypeInfoVariant::ARRAY != held->variant
				|| ArrayType::DYNAMIC != static_cast<TypeInfoArray const*>(held)->array_type) {
				return std::nullopt;
			}
			const Value count = count_of(analysis, array);
			if (!count.known || 0 != count.spread || ZERO == count.term) {
				return std::nullopt;
			}
			const Term after = term_for(analysis, TermKind::LOCAL, paren, "array count", true);
			forget_local(analysis, facts, paren);
			if (fixed.has_value()) {
				add_value_equal(analysis, facts, after, *fixed);
			}
			else {
				// after == count + delta, which for one taken away is never less than 0: it's ended the program first
				add_equal(facts, after, count.term, count.offset + delta);
			}
			return CountChange{ after, count };
		}

		// And after the call, once what it writes is forgotten: the count is that term.
		void array_count_after(Facts& facts, const CountChange& change) {
			add_equal(facts, change.count.term, change.after, -change.count.offset);
		}

		// A count or field a call leaves (LeftBound), as the caller's term, and a term of the call's own it equals after it.
		struct LeftChange {
			Term term;
			Term after;
		};

		std::vector<LeftChange> left_before(Analysis& analysis, Facts& facts, const CheckedNode* found, const ast::Node* paren,
			const std::vector<ast::Node*>& arguments, const std::vector<Value>& values);
		void forget_call(Analysis& analysis, Facts& facts, const CallWrites& writes, const ast::Node* paren,
			const Declaration* callee, const std::vector<ast::Node*>& arguments);

		Chain evaluate_steps(Analysis& analysis, Facts& facts, ast::Node* node, size_t start, Chain current) {
			for (size_t i = start; i < node->children.size(); ++i) {
				ast::Node* child = node->children[i];
				std::vector<ast::Node*> arguments;
				while (i + 1 < node->children.size() && !is_postfix_marker(node->children[i + 1])) {
					arguments.push_back(node->children[++i]);
				}
				const ast::NodeType type = child->node_type;
				if (ast::NodeType::PAREN_GROUP == type && arguments.empty() && !child->children.empty()) {
					arguments.assign(child->children.begin(), child->children.end());
				}
				ast::Node* where = ast::NodeType::DOT_ACCESS == type && !arguments.empty() ? arguments[0] : child;
				const CheckedNode* found = found_at(analysis, where);
				if (found == nullptr || ValueKind::POISONED == found->kind) {
					Chain unknown;
					unknown.pathless = true;
					return unknown;
				}
				Chain next;
				next.kind = found->kind;
				next.type = found->type;
				if (ast::NodeType::DOT_ACCESS == type) {
					if (ValueKind::PACKAGE == current.kind) {
						next = evaluate_name(analysis, found);
					}
					else if (ValueKind::TYPE == current.kind) {
						// An enum's member
						next.pathless = true;
						if (auto value = enum_value(found->type, arguments[0]->value.value)) {
							next.value = constant(*value);
						}
					}
					else {
						const std::string member = text_of(arguments[0]->value.value);
						next.local = current.local;
						next.pathless = current.pathless;
						next.indexed_by = current.indexed_by;
						// Through a pointer, what it points to
						next.path = current.path + (is_variant(current.type, TypeInfoVariant::POINTER) ? "^." : ".") + member
							+ member_bytes(current.type, arguments[0]->value.value);
						// What it reads: through a pointer, what that points to, then the member
						next.footprint = current.footprint;
						TypeInfo const* holder = current.type;
						if (is_variant(holder, TypeInfoVariant::POINTER)) {
							enter_pointee(next.footprint, holder);
							holder = static_cast<TypeInfoPointer const*>(base(holder))->base_type;
						}
						if (next.footprint.has_value()) {
							if (is_header(holder) && found->type != nullptr) {
								step_into(*next.footprint, "hdr." + member, found->type);
							}
							else if (!member_steps(holder, arguments[0]->value.value, *next.footprint)) {
								next.footprint.reset();
							}
						}
						if (member == "count" && is_indexable(current.type)) {
							next.value = count_of(analysis, current);
						}
						// Through a pointer to an array, its count, the same term as indexing through the pointer uses
						else if (member == "count" && is_variant(current.type, TypeInfoVariant::POINTER) && is_indexable(holder)) {
							Chain pointee = current;
							enter_pointee(pointee.footprint, current.type);
							pointee.type = static_cast<TypeInfoPointer const*>(base(current.type))->base_type;
							pointee.path += "^";
							next.value = count_of(analysis, pointee);
						}
						// An integer field reached from a local, like text.count: a path of its own
						else if (is_variant(found->type, TypeInfoVariant::INTEGER) && next.local != nullptr && !next.pathless) {
							next.value = of_term(bounded_by_type(analysis,
								path_term(analysis, next, next.path + "#", is_unsigned(found->type), next.footprint), found->type));
						}
						// A field with #at_most is at most that wherever it's read, as every store to it is proven to keep it
						if (is_variant(found->type, TypeInfoVariant::INTEGER)) {
							next.at_most = field_at_most(current.type, arguments[0]->value.value);
							if (next.at_most.has_value()) {
								if (next.value.known && ZERO != next.value.term && 0 == next.value.offset && 0 == next.value.spread) {
									add(facts, next.value.term, ZERO, *next.at_most);
								}
								else if (!next.value.known) {
									next.value.at_most = *next.at_most;
									next.value.nonnegative = next.value.nonnegative || is_unsigned(found->type);
								}
							}
						}
					}
				}
				else if (ast::NodeType::PAREN_GROUP == type) {
					const bool asserts = is_runtime_assert(found);
					std::vector<Value> values;
					if (asserts && !arguments.empty()) {
						auto [holds, fails] = condition(analysis, facts, arguments[0]);
						evaluate_arguments(analysis, holds, { arguments.begin() + 1, arguments.end() });
						facts = holds;
					}
					else {
						values = evaluate_arguments(analysis, facts, arguments);
					}
					// What the call may have written, which is forgotten (call_effects); a builtin writes nothing
					const CallWrites writes = ValueKind::BUILTIN_FUNCTION != current.kind
						? call_writes(analysis.checked, found, arguments, analysis.effects) : CallWrites{};
					const Effects& effects = writes.all;
					// A result with a count, which what's given for it is read for as it was before the call (call_count)
					const bool counted = analysis.summaries != nullptr && found->called_declaration != nullptr
						&& is_counted(found->type);
					const Facts before = counted ? facts : Facts{};
					const std::optional<CountChange> change = ValueKind::BUILTIN_FUNCTION != current.kind
						? array_count_before(analysis, facts, found, child, arguments, values) : std::nullopt;
					// What the function leaves in memory it's given, as terms of the call's own (left_before)
					const std::vector<LeftChange> left = ValueKind::BUILTIN_FUNCTION != current.kind
						? left_before(analysis, facts, found, child, arguments, values) : std::vector<LeftChange>{};
					forget_call(analysis, facts, writes, child, found->called_declaration, arguments);
					for (const LeftChange& each : left) {
						// Still the call's doing, when what it leaves doesn't prove what's needed
						auto by = facts.forgotten.find(each.term);
						const std::optional<ForgottenBy> kept = by != facts.forgotten.end()
							? std::optional<ForgottenBy>(by->second) : std::nullopt;
						forget(facts, [&](Term term) { return term == each.term; });
						add_equal(facts, each.term, each.after, 0);
						if (kept.has_value()) {
							facts.forgotten[each.term] = *kept;
						}
					}
					if (change.has_value()) {
						array_count_after(facts, *change);
					}
					next.pathless = true;
					// view_of(pointer, count) and string_of(pointer, count) have that count
					Declaration* called = found->called_declaration;
					if (called != nullptr && called->generic != nullptr) {
						called = called->generic;
					}
					if (called != nullptr && (is_text(called->name, "view_of") || is_text(called->name, "string_of"))
						&& values.size() == 2) {
						next.count = values[1];
					}
					// base's min, max and clamp of integers: what the if each stands for gives
					if (is_variant(found->type, TypeInfoVariant::INTEGER) && is_builtin_choice(called, arguments, values)) {
						next.value = choose(analysis, facts, called, child, found->type, values);
					}
					// An integer result: what the function's returns are proven to be, once every body's checked
					else if (analysis.summaries != nullptr && found->called_declaration != nullptr
						&& is_variant(found->type, TypeInfoVariant::INTEGER)) {
						call_result(analysis, facts, found, child, arguments, effects, next.value);
					}
					// A view, dynamic array or string result: what every return's count is
					if (counted && !next.count.has_value()) {
						next.count = call_count(analysis, facts, before, found, child, arguments, effects);
					}
					next.never_returns = (found->called != nullptr && found->called->never_returns)
						|| (ValueKind::BUILTIN_FUNCTION == current.kind && current.never_returns);
				}
				else if (ast::NodeType::ARRAY_DIMENSION == type) {
					if (ValueKind::GENERIC_FUNCTION == current.kind || ValueKind::TYPE == current.kind || arguments.empty()) {
						next = current;
						next.kind = found->kind;
						next.type = found->type;
					}
					else {
						Chain collection = current;
						// Through a pointer to an array, the array
						if (is_variant(collection.type, TypeInfoVariant::POINTER)) {
							enter_pointee(collection.footprint, collection.type);
							collection.type = static_cast<TypeInfoPointer const*>(base(collection.type))->base_type;
							collection.path += "^";
						}
						ast::Node* index = arguments[0];
						next.pathless = true;
						// Whatever the index, what it reaches is inside the array, when that has a path
						if (collection.local != nullptr && !collection.pathless) {
							next.within = collection.path;
							next.within_local = collection.local;
						}
						// m[row, column]: each proven below the matrix's rows or columns (docs/types.md, Matrices)
						if (is_variant(collection.type, TypeInfoVariant::MATRIX) && arguments.size() == 2) {
							auto matrix = static_cast<TypeInfoMatrix const*>(base(collection.type));
							for (size_t k = 0; k < 2; ++k) {
								Chain dimension;
								dimension.type = BUILTIN_usize;
								dimension.pathless = true;
								dimension.count = constant(static_cast<int64_t>(k == 0 ? matrix->rows : matrix->columns));
								const Value at = evaluate(analysis, facts, arguments[k]);
								check_index(analysis, facts, dimension, arguments[k], at);
							}
						}
						else if (is_indexable(collection.type)) {
							if (is_range(index) || ast::NodeType::RANGE_ARRAY == index->node_type) {
								next.count = check_slice(analysis, facts, collection, index);
							}
							else {
								const Value at = evaluate(analysis, facts, index);
								check_index(analysis, facts, collection, index, at);
								/*
								 * An element at a constant or a local's index keeps a path, like names[2] or
								 * items[i], so what's learned about its fields, like names[2].count, is kept
								 * until the array, the index or memory the elements are in changes. Only a
								 * static array's elements are in the local itself.
								 */
								const bool constant_index = at.known && ZERO == at.term && 0 == at.spread;
								const bool local_index = at.known && ZERO != at.term && 0 == at.spread && 0 == at.offset
									&& TermKind::LOCAL == analysis.terms[at.term].kind;
								if (collection.local != nullptr && !collection.pathless && (constant_index || local_index)) {
									next.local = collection.local;
									next.pathless = false;
									next.indexed_by = collection.indexed_by;
									const std::string inside = static_count(collection.type).has_value() ? "" : "^";
									if (constant_index) {
										next.path = std::format("{}{}[{}]", collection.path, inside, at.offset);
									}
									else {
										next.path = std::format("{}{}[L{}]", collection.path, inside, at.term);
										next.indexed_by.push_back(analysis.terms[at.term].local);
									}
									/*
									 * What it reads: a fixed array's element in place; a view's or a dynamic array's
									 * through the pointer to its elements, which may be anywhere. An index's local whose
									 * address is taken is memory too.
									 */
									next.footprint = collection.footprint;
									if (next.footprint.has_value() && found->type != nullptr) {
										if (!inside.empty()) {
											step_into(*next.footprint, "hdr.data", BUILTIN_rawptr);
											enter(*next.footprint, found->type);
										}
										step_into(*next.footprint, "elem:" + type_key(found->type), found->type);
										if (local_index && analysis.address_taken.contains(analysis.terms[at.term].local)) {
											const std::optional<Footprint>& index_read = analysis.terms[at.term].footprint;
											if (index_read.has_value() && !index_read->roots.empty()) {
												next.footprint->roots.push_back(index_read->roots[0]);
												next.footprint->objects.push_back(index_read->roots[0]);
											}
											else {
												next.footprint.reset();
											}
										}
									}
									else {
										next.footprint.reset();
									}
								}
							}
						}
						else {
							evaluate(analysis, facts, index);
						}
					}
				}
				else {
					// ^: what a pointer points to
					next.local = current.local;
					next.pathless = current.pathless;
					next.path = current.path + "^";
					next.footprint = current.footprint;
					enter_pointee(next.footprint, current.type);
					// An integer pointed to, like most^, is a path of its own, as a field reached from a local is
					if (is_variant(found->type, TypeInfoVariant::INTEGER) && next.local != nullptr && !next.pathless) {
						next.value = of_term(bounded_by_type(analysis,
							path_term(analysis, next, next.path + "#", is_unsigned(found->type), next.footprint), found->type));
					}
				}
				// An element's array, which what's reached from it is inside too
				if (next.within.empty() && !current.within.empty()) {
					next.within = current.within;
					next.within_local = current.within_local;
				}
				current = next;
			}
			return current;
		}

		Chain evaluate_chain(Analysis& analysis, Facts& facts, ast::Node* node) {
			const CheckedNode* whole = found_at(analysis, node);
			if (whole != nullptr && ValueKind::TYPE == whole->kind) {
				Chain type;
				type.kind = ValueKind::TYPE;
				type.pathless = true;
				return type;
			}
			const CheckedNode* head = head_of(analysis, node);
			if (node->children.empty() || head == nullptr) {
				Chain chain = evaluate_name(analysis, head != nullptr ? head : whole);
				if (ValueKind::BUILTIN_FUNCTION == chain.kind && is_text(node->value.value, "todo")) {
					chain.never_returns = true;
				}
				return chain;
			}
			ast::Node* name = head->next > 0 ? node->children[head->next - 1] : node;
			Chain current = evaluate_name(analysis, head);
			if (ValueKind::BUILTIN_FUNCTION == current.kind && is_text(name->value.value, "todo")) {
				current.never_returns = true;
			}
			return evaluate_steps(analysis, facts, node, head->next, current);
		}

		// Whether an expression statement ends what follows it, like a call to a #never_returns function.
		bool ends(Analysis& analysis, Facts& facts, ast::Node* node) {
			if (ast::NodeType::IDENTIFIER == node->node_type) {
				return evaluate_chain(analysis, facts, node).never_returns;
			}
			evaluate(analysis, facts, node);
			return false;
		}

		// The most a term can be, from the facts: term - 0 <= c.
		std::optional<int64_t> upper_bound(const Analysis& analysis, const Facts& facts, Term term) {
			const Closure closure = close(analysis, facts, { term });
			const int64_t c = closure.distance[closure.index.at(ZERO)][closure.index.at(term)];
			return c < UNBOUNDED ? std::optional<int64_t>(c) : std::nullopt;
		}

		// The least a term can be, from the facts: 0 - term <= c.
		std::optional<int64_t> lower_bound(const Analysis& analysis, const Facts& facts, Term term) {
			const Closure closure = close(analysis, facts, { term });
			const int64_t c = closure.distance[closure.index.at(term)][closure.index.at(ZERO)];
			return c < UNBOUNDED ? std::optional<int64_t>(-c) : std::nullopt;
		}

		/*
		 * left op right. unsigned_operands says the operation is on unsigned integers, whose remainder
		 * by a positive constant is below it whatever the left was, wrapped or not.
		 */
		Value combine(const Analysis& analysis, const Facts& facts, TokenType op, Value left, Value right, bool unsigned_operands) {
			// Addition either way around: the term on the left
			if (TokenType::OPERATOR_PLUS == op && !(left.known && ZERO != left.term) && right.known && ZERO != right.term) {
				std::swap(left, right);
			}
			// A constant times a term, like 4 * i, is the term times the constant
			if (TokenType::OPERATOR_MULTIPLY == op && left.known && ZERO == left.term && right.known && ZERO != right.term) {
				std::swap(left, right);
			}
			// A constant times a bounded value, like 16 * (round % 10): the bounded value on the left
			if (TokenType::OPERATOR_MULTIPLY == op && left.known && ZERO == left.term && !right.known && right.at_most.has_value()) {
				std::swap(left, right);
			}
			// A bounded value times a positive constant, like (round % 10) * 16: still bounded
			if (TokenType::OPERATOR_MULTIPLY == op && !left.known && left.at_most.has_value() && left.nonnegative && right.known
				&& ZERO == right.term && right.offset > 0 && *left.at_most < (int64_t{ 1 } << 30) && right.offset < (int64_t{ 1 } << 30)) {
				Value product;
				product.at_most = *left.at_most * right.offset;
				product.nonnegative = true;
				return product;
			}
			// A constant plus a bounded value, like 3 + 4 * i: the bounded value on the left
			if (TokenType::OPERATOR_PLUS == op && left.known && ZERO == left.term && !right.known && right.at_most.has_value()) {
				std::swap(left, right);
			}
			// A bounded term times a positive constant: a bound
			if (TokenType::OPERATOR_MULTIPLY == op && left.known && ZERO != left.term && right.known && ZERO == right.term
				&& right.offset > 0 && right.offset < (int64_t{ 1 } << 20) && proves(analysis, facts, ZERO, left.term, left.offset)) {
				if (auto most = upper_bound(analysis, facts, left.term); most.has_value() && *most + left.offset + left.spread < (int64_t{ 1 } << 40)) {
					Value product;
					product.at_most = (*most + left.offset + left.spread) * right.offset;
					product.nonnegative = true;
					return product;
				}
			}
			// A term plus something with a small known range: the term, spread over that range
			if (TokenType::OPERATOR_PLUS == op && left.known && ZERO != left.term) {
				std::optional<std::pair<int64_t, int64_t>> range;
				if (right.known && ZERO != right.term) {
					auto least = lower_bound(analysis, facts, right.term);
					auto most = upper_bound(analysis, facts, right.term);
					if (least.has_value() && most.has_value() && *most - *least < LARGEST_COUNT) {
						range = std::make_pair(*least + right.offset, *most + right.offset + right.spread);
					}
				}
				else if (!right.known && right.at_most.has_value() && right.nonnegative) {
					range = std::make_pair(int64_t{ 0 }, *right.at_most);
				}
				if (range.has_value()) {
					Value sum = left;
					sum.offset += range->first;
					sum.spread += range->second - range->first;
					return sum;
				}
			}
			// A bounded value plus a constant, like 4 * i + 3: still bounded, and not negative if the constant isn't
			if (TokenType::OPERATOR_PLUS == op && !left.known && left.at_most.has_value() && left.nonnegative && right.known
				&& ZERO == right.term && right.offset >= 0 && *left.at_most < (int64_t{ 1 } << 40) && right.offset < (int64_t{ 1 } << 40)) {
				Value sum;
				sum.at_most = *left.at_most + right.offset;
				sum.nonnegative = true;
				return sum;
			}
			// Two bounded values, like 16 * b + 4 * j: bounded by the sum of their bounds
			if (TokenType::OPERATOR_PLUS == op && !left.known && left.at_most.has_value() && left.nonnegative && !right.known
				&& right.at_most.has_value() && right.nonnegative && *left.at_most < (int64_t{ 1 } << 40) && *right.at_most < (int64_t{ 1 } << 40)) {
				Value sum;
				sum.at_most = *left.at_most + *right.at_most;
				sum.nonnegative = true;
				return sum;
			}
			// A term divided or shifted: what's known of its range, as a bound
			if (left.known && ZERO != left.term && right.known && ZERO == right.term
				&& (TokenType::OPERATOR_DIVIDE == op || TokenType::OPERATOR_RIGHT_SHIFT_LOGICAL == op
					|| TokenType::OPERATOR_RIGHT_SHIFT_ARITHMETIC == op)
				&& proves(analysis, facts, ZERO, left.term, left.offset)) {
				if (auto most = upper_bound(analysis, facts, left.term)) {
					Value bounded;
					bounded.at_most = *most + left.offset;
					bounded.nonnegative = true;
					left = bounded;
				}
			}
			// Whether a value is known not to be negative: an unsigned term, or a bound that says so
			auto nonnegative = [&](const Value& value) {
				return value.nonnegative || (value.known && value.offset >= 0 && analysis.terms[value.term].nonnegative)
					// Or proven, like a loop's name from 0: 0 - term <= offset
					|| (value.known && proves(analysis, facts, ZERO, value.term, value.offset));
			};
			if (TokenType::OPERATOR_PLUS == op) {
				if (left.known && right.known && (ZERO == left.term || ZERO == right.term)) {
					Value sum = constant(left.offset + right.offset);
					sum.term = ZERO == left.term ? right.term : left.term;
					return sum;
				}
			}
			if (TokenType::OPERATOR_MINUS == op && left.known && right.known && ZERO == right.term) {
				Value difference = left;
				difference.offset -= right.offset;
				return difference;
			}
			if (left.known && right.known && ZERO == left.term && ZERO == right.term) {
				const int64_t a = left.offset;
				const int64_t b = right.offset;
				if (TokenType::OPERATOR_MULTIPLY == op && std::abs(a) < (int64_t{ 1 } << 30) && std::abs(b) < (int64_t{ 1 } << 30)) {
					return constant(a * b);
				}
				if (TokenType::OPERATOR_DIVIDE == op && b != 0) {
					return constant(a / b);
				}
			}
			Value result;
			// x & mask is at most mask, and x % m less than m, for a constant that isn't negative
			if (TokenType::SYM_AMPERSAND == op && right.known && ZERO == right.term && right.offset >= 0) {
				result.at_most = right.offset;
				result.nonnegative = true;
			}
			if (TokenType::SYM_AMPERSAND == op && left.known && ZERO == left.term && left.offset >= 0) {
				result.at_most = left.offset;
				result.nonnegative = true;
			}
			/*
			 * Bitwise, of two values from 0 to what each is at most: a & b is at most the smaller, and a | b and a ^ b at
			 * most every bit up to the larger's highest set, like h ^ (h >> 4) for an h at most 255
			 */
			if (TokenType::SYM_AMPERSAND == op || TokenType::OPERATOR_BITWISE_OR == op || TokenType::OPERATOR_BITWISE_XOR == op) {
				auto most = [&](const Value& value) -> std::optional<int64_t> {
					if (!nonnegative(value)) {
						return std::nullopt;
					}
					if (value.known && ZERO == value.term) {
						return value.offset + value.spread;
					}
					if (value.known) {
						auto upper = upper_bound(analysis, facts, value.term);
						return upper.has_value() ? std::optional<int64_t>(*upper + value.offset + value.spread) : std::nullopt;
					}
					return value.at_most;
				};
				const std::optional<int64_t> a = most(left);
				const std::optional<int64_t> b = most(right);
				// a & b clears bits of each, so it's at most either one that's from 0 to a bound, whatever the other
				if (TokenType::SYM_AMPERSAND == op && (a.has_value() != b.has_value()) && a.value_or(b.value_or(-1)) >= 0) {
					const int64_t bound = a.value_or(b.value_or(0));
					result.at_most = result.at_most.has_value() ? std::min(*result.at_most, bound) : bound;
					result.nonnegative = true;
				}
				if (a.has_value() && b.has_value() && *a >= 0 && *b >= 0 && *a < (int64_t{ 1 } << 62) && *b < (int64_t{ 1 } << 62)) {
					int64_t bits = std::max(*a, *b);
					// Every bit below the highest set: 0b0101 becomes 0b0111
					for (int shift = 1; shift < 64; shift *= 2) {
						bits |= bits >> shift;
					}
					const int64_t bound = TokenType::SYM_AMPERSAND == op ? std::min(*a, *b) : bits;
					result.at_most = result.at_most.has_value() ? std::min(*result.at_most, bound) : bound;
					result.nonnegative = true;
				}
			}
			if ((TokenType::OPERATOR_MODULUS == op || TokenType::OPERATOR_REMAINDER == op) && right.known && ZERO == right.term
				&& right.offset > 0 && (nonnegative(left) || unsigned_operands || TokenType::OPERATOR_REMAINDER == op)) {
				// %% is floored, so by a positive constant it's never negative, whatever the left is
				result.at_most = right.offset - 1;
				result.nonnegative = true;
			}
			// x % m for a variable m that's bounded: less than its most
			if ((TokenType::OPERATOR_MODULUS == op || TokenType::OPERATOR_REMAINDER == op) && right.known && ZERO != right.term
				&& nonnegative(left) && proves(analysis, facts, ZERO, right.term, right.offset - 1)) {
				if (auto most = upper_bound(analysis, facts, right.term)) {
					result.at_most = *most + right.offset + right.spread - 1;
					result.nonnegative = true;
				}
			}
			// x % m for any m, like a count: less than m, since % by zero never gives a value
			if ((TokenType::OPERATOR_MODULUS == op || TokenType::OPERATOR_REMAINDER == op) && right.known && ZERO != right.term
				&& right.spread == 0 && (nonnegative(left) || unsigned_operands)) {
				result.at_most_term = std::make_pair(right.term, right.offset - 1);
				result.nonnegative = true;
			}
			/*
			 * a - b, with b at least 0 and at most a, so it can't wrap: from 0 to a, like what's left of a queue's count
			 * once the first b are taken
			 */
			if (TokenType::OPERATOR_MINUS == op && left.known && ZERO != left.term && 0 == left.spread && right.known
				&& ZERO != right.term && nonnegative(right)
				&& proves(analysis, facts, right.term, left.term, left.offset - right.offset - right.spread)) {
				result.at_most_term = std::make_pair(left.term, left.offset);
				result.taken = std::make_pair(right.term, right.offset + right.spread);
				result.nonnegative = true;
			}
			// And a constant from that, like n - i - 1: from 0 to n - 1, with b + 1 at most a
			if (TokenType::OPERATOR_MINUS == op && !left.known && left.taken.has_value() && left.at_most_term.has_value()
				&& right.known && ZERO == right.term && 0 == right.spread && right.offset >= 0
				&& proves(analysis, facts, left.taken->first, left.at_most_term->first,
					left.at_most_term->second - left.taken->second - right.offset)) {
				result.at_most_term = std::make_pair(left.at_most_term->first, left.at_most_term->second - right.offset);
				result.taken = left.taken;
				result.nonnegative = true;
			}
			// A bounded value divided by a positive constant, or shifted right
			if ((TokenType::OPERATOR_DIVIDE == op || TokenType::OPERATOR_RIGHT_SHIFT_LOGICAL == op
				|| TokenType::OPERATOR_RIGHT_SHIFT_ARITHMETIC == op) && !left.known
				&& left.at_most.has_value() && left.nonnegative && right.known && ZERO == right.term && right.offset > 0
				&& (TokenType::OPERATOR_DIVIDE == op || right.offset < 63)) {
				result.at_most = TokenType::OPERATOR_DIVIDE == op ? *left.at_most / right.offset : *left.at_most >> right.offset;
				result.nonnegative = true;
			}
			return result;
		}

		bool is_comparison(TokenType op) {
			return TokenType::OPERATOR_EQUAL == op || TokenType::OPERATOR_NOT_EQUAL == op
				|| TokenType::SYM_LT == op || TokenType::SYM_GT == op
				|| TokenType::OPERATOR_LESS_THAN_OR_EQUAL == op || TokenType::OPERATOR_GREATER_THAN_OR_EQUAL == op;
		}

		ast::Node* else_of(ast::Node* if_node);
		bool fits(const Analysis& analysis, const Facts& facts, const Value& value, int64_t most);

		/*
		 * Whether a branch's last statement is the value it gives, as an if expression's is: an expression, not a
		 * definition, an assignment, or a statement that leaves.
		 */
		bool gives_value(const ast::Node* statement) {
			const ast::NodeType type = statement->node_type;
			return ast::NodeType::DEFINITION != type && ast::NodeType::RETURN != type && ast::NodeType::GIVE != type
				&& !is_assignment(statement);
		}

		/*
		 * An if expression of an integer type: a term of its own, which each branch says is its value, joined where they
		 * meet, so n :: if a < b.count { a } else { b.count } is known to be at most b.count. Each time it's evaluated
		 * it's a value of its own, what was known of it before forgotten.
		 */
		Value evaluate_if(Analysis& analysis, Facts& facts, ast::Node* node, Term result) {
			auto [when_true, when_false] = condition(analysis, facts, node->children[0]);
			auto branch = [&](Facts& branch_facts, ast::Node* block) {
				if (ast::NodeType::IF == block->node_type) {
					evaluate_if(analysis, branch_facts, block, result);
					return;
				}
				const size_t count = block->children.size();
				for (size_t i = 0; i + 1 < count; ++i) {
					walk_statement(analysis, branch_facts, block->children[i]);
				}
				if (count == 0) {
					return;
				}
				ast::Node* last = block->children[count - 1];
				if (!branch_facts.reachable || !gives_value(last)) {
					walk_statement(analysis, branch_facts, last);
					return;
				}
				const Value value = evaluate(analysis, branch_facts, last);
				add_value_equal(analysis, branch_facts, result, value);
			};
			branch(when_true, node->children[1]);
			ast::Node* otherwise = else_of(node);
			if (otherwise != nullptr) {
				branch(when_false, otherwise);
			}
			facts = join(analysis, when_true, when_false);
			return of_term(result);
		}

		Value evaluate(Analysis& analysis, Facts& facts, ast::Node* node) {
			const ast::NodeType type = node->node_type;
			if (ast::NodeType::LITERAL == type) {
				int64_t value = 0;
				if (TokenType::LITERAL_INTEGER == node->value.type && parse_integer(text_of(node->value.value), value)) {
					return constant(value);
				}
				return Value{};
			}
			if (ast::NodeType::IDENTIFIER == type) {
				Chain chain = evaluate_chain(analysis, facts, node);
				Value value = chain.value;
				if (!value.known && is_unsigned(chain.type)) {
					value.nonnegative = true;
				}
				if (!value.known) {
					if (auto largest = enum_maximum(chain.type)) {
						value.at_most = *largest;
						value.nonnegative = true;
					}
				}
				return value;
			}
			if (ast::NodeType::PAREN_GROUP == type && node->children.size() == 1) {
				return evaluate(analysis, facts, node->children[0]);
			}
			if (ast::NodeType::UNARY_OPERATOR == type) {
				// &field of one with #at_most: what's stored through the pointer couldn't be proven to keep it
				if (TokenType::SYM_AMPERSAND == node->value.type && !node->children.empty()) {
					Facts reading = facts;
					const Chain taken = evaluate_chain(analysis, reading, node->children[0]);
					if (taken.at_most.has_value()) {
						report(analysis, node, std::format(
							"its address can't be taken, as it's #at_most({}) and what's stored through a pointer isn't proven",
							*taken.at_most), ErrorCode::E4048);
					}
				}
				if (TokenType::OPERATOR_MINUS == node->value.type && !node->children.empty()) {
					Value operand = evaluate(analysis, facts, node->children[0]);
					return operand.known && ZERO == operand.term ? constant(-operand.offset) : Value{};
				}
				// call()? goes on only when the call succeeded, which for one with a guard says what was given for it held
				if (TokenType::SYM_QUESTION == node->value.type && node->children.size() == 1) {
					if (std::optional<Facts> held = guarded(analysis, facts, node->children[0])) {
						facts = std::move(*held);
						return Value{};
					}
				}
				for (ast::Node* child : node->children) {
					evaluate(analysis, facts, child);
				}
				// x or_break and x or_continue leave with what's known here, as break and continue do
				std::vector<LoopFrame*> breakables = breakables_of(analysis.loops);
				if (TokenType::KEYWORD_OR_BREAK == node->value.type && !breakables.empty()) {
					breakables.back()->breaks.push_back(facts);
				}
				else if (TokenType::KEYWORD_OR_CONTINUE == node->value.type) {
					for (auto frame = analysis.loops.rbegin(); frame != analysis.loops.rend(); ++frame) {
						if (!frame->is_switch && !frame->computes) {
							frame->continues.push_back(facts);
							break;
						}
					}
				}
				return Value{};
			}
			if (ast::NodeType::BINARY_OPERATOR == type && node->children.size() == 2) {
				const TokenType op = node->value.type;
				if (TokenType::OPERATOR_AND == op || TokenType::OPERATOR_OR == op || is_comparison(op)) {
					condition(analysis, facts, node);
					return Value{};
				}
				if (TokenType::OPERATOR_PIPE == op) {
					evaluate(analysis, facts, node->children[0]);
					Chain right = evaluate_chain(analysis, facts, node->children[1]);
					evaluate_steps(analysis, facts, node, 2, right);
					forget_memory(analysis, facts, writes_everything());
					return Value{};
				}
				if (TokenType::KEYWORD_OR_ELSE == op || TokenType::KEYWORD_OR_RETURN == op) {
					evaluate(analysis, facts, node->children[0]);
					Facts otherwise = facts;
					// or_else { ... }: statements, after which facts go on only if they don't leave
					if (ast::NodeType::BLOCK == node->children[1]->node_type) {
						walk_block(analysis, otherwise, node->children[1]);
					}
					else {
						evaluate(analysis, otherwise, node->children[1]);
					}
					facts = join(analysis, facts, otherwise);
					return Value{};
				}
				Value left = evaluate(analysis, facts, node->children[0]);
				Value right = evaluate(analysis, facts, node->children[1]);
				if (TokenType::OPERATOR_DIVIDE == op || TokenType::OPERATOR_MODULUS == op || TokenType::OPERATOR_REMAINDER == op) {
					const CheckedNode* result = found_at(analysis, node);
					note_divisor(analysis, facts, node, right, result != nullptr ? result->type : nullptr);
				}
				const CheckedNode* operand = found_at(analysis, node->children[0]);
				Value result = combine(analysis, facts, op, left, right, operand != nullptr && is_unsigned(operand->type));
				// Two terms added, like at + i: also the term that's exactly that sum
				if (TokenType::OPERATOR_PLUS == op && left.known && right.known && ZERO != left.term && ZERO != right.term
					&& 0 == left.offset && 0 == right.offset && 0 == left.spread && 0 == right.spread) {
					result.sum = sum_term(analysis, left.term, right.term);
				}
				return result;
			}
			if (ast::NodeType::CAST == type) {
				// auto_cast(x), and (x) before a chain, have no type before the value
				const bool automatic = TokenType::KEYWORD_AUTO_CAST == node->value.type || TokenType::SYM_LPAREN == node->value.type;
				const size_t value_index = automatic ? 0 : 1;
				if (node->children.size() <= value_index) {
					return Value{};
				}
				Value value = evaluate(analysis, facts, node->children[value_index]);
				const CheckedNode* head = head_of(analysis, node);
				// An integer cast keeps the value: a negative one fails being at least 0 anyway
				const bool integer = head != nullptr && is_variant(head->type, TypeInfoVariant::INTEGER);
				Chain chain;
				chain.type = head != nullptr ? head->type : nullptr;
				chain.pathless = true;
				chain.value = integer ? value : Value{};
				// From a float: what the conversion's saturating makes of a clamped one (float_cast)
				const CheckedNode* from = found_at(analysis, node->children[value_index]);
				if (integer && from != nullptr && is_variant(from->type, TypeInfoVariant::FLOAT)) {
					chain.value = float_cast(analysis, node->children[value_index], head->type);
				}
				// A string literal's count is its length, like "abc"[1]'s
				ast::Node* operand = node->children[value_index];
				if (ast::NodeType::LITERAL == operand->node_type && TokenType::LITERAL_STRING == operand->value.type) {
					chain.count = constant(static_cast<int64_t>(ast::string_value(operand).size()));
				}
				return evaluate_steps(analysis, facts, node, automatic ? 1 : 2, chain).value;
			}
			if (ast::NodeType::IF == type) {
				// One of an integer type is a value: a term of its own, which its branches give (evaluate_if)
				const CheckedNode* found = found_at(analysis, node);
				if (found != nullptr && is_variant(found->type, TypeInfoVariant::INTEGER) && else_of(node) != nullptr) {
					const Term result = bounded_by_type(analysis,
						term_for(analysis, TermKind::LOCAL, node, "if", is_unsigned(found->type)), found->type);
					forget_local(analysis, facts, node);
					return evaluate_if(analysis, facts, node, result);
				}
				walk_statement(analysis, facts, node);
				return Value{};
			}
			if (ast::NodeType::MATCH == type) {
				walk_statement(analysis, facts, node);
				return Value{};
			}
			// compute[T] { ... }: its block, left by give with what's known there, joined after it
			if (ast::NodeType::COMPUTE == type && node->children.size() == 2) {
				LoopFrame compute;
				compute.computes = true;
				analysis.loops.push_back(std::move(compute));
				walk_block(analysis, facts, node->children[1]);
				LoopFrame frame = std::move(analysis.loops.back());
				analysis.loops.pop_back();
				Facts after = unreachable();
				for (const Facts& each : frame.breaks) {
					after = join(analysis, after, each);
				}
				facts = after;
				return Value{};
			}
			if (ast::NodeType::DIRECTIVE == type) {
				return Value{};
			}
			if (ast::NodeType::ENUM_SHORTHAND == type) {
				// A variant's value, like .Ok(items[i]): its indexes are checked like any other's
				for (ast::Node* child : node->children) {
					if (ast::NodeType::PAREN_GROUP == child->node_type) {
						for (ast::Node* given : child->children) {
							evaluate(analysis, facts, given);
						}
					}
					else if (ast::NodeType::DIRECTIVE != child->node_type) {
						evaluate(analysis, facts, child);
					}
				}
				const CheckedNode* found = found_at(analysis, node);
				if (found != nullptr) {
					if (auto value = enum_value(found->type, node->value.value)) {
						return constant(*value);
					}
				}
				return Value{};
			}
			if (ast::NodeType::STRUCT_LITERAL == type || ast::NodeType::ARRAY_LITERAL == type) {
				// A struct's: each field with #at_most it gives, proven at most that, by name or in order
				const CheckedNode* literal = found_at(analysis, node);
				TypeInfo const* structure = ast::NodeType::STRUCT_LITERAL == type && literal != nullptr && literal->type != nullptr
					? base(literal->type) : nullptr;
				if (structure != nullptr && TypeInfoVariant::STRUCT != structure->variant) {
					structure = nullptr;
				}
				size_t position = 0;
				for (ast::Node* child : node->children) {
					if (ast::NodeType::LIST != child->node_type) {
						continue;
					}
					for (ast::Node* element : child->children) {
						const bool named = ast::NodeType::BINARY_OPERATOR == element->node_type && is_assign(element)
							&& element->children.size() == 2;
						const Value given = evaluate(analysis, facts, named ? element->children[1] : element);
						if (structure == nullptr) {
							continue;
						}
						InternedString field = nullptr;
						if (named) {
							field = element->children[0]->value.value;
						}
						else {
							const auto& members = static_cast<TypeInfoStruct const*>(structure)->members;
							field = position < members.size() && !members[position].is_using ? members[position].name : nullptr;
							++position;
						}
						const std::optional<int64_t> most = field_at_most(structure, field);
						if (most.has_value() && !fits(analysis, facts, given, *most)) {
							report(analysis, element, std::format(
								"{} is #at_most({}), and what it's given isn't proven to be: check it against that first",
								text_of(field), *most), ErrorCode::E4048);
						}
					}
				}
			}
			return Value{};
		}

		// ---------------------------------------------------------------------------------------------
		// Conditions

		// The most a value is known to be, if anything bounds it from above.
		std::optional<int64_t> most_of(const Analysis& analysis, const Facts& facts, const Value& value) {
			if (value.known) {
				if (ZERO == value.term) {
					return value.offset + value.spread;
				}
				if (auto most = upper_bound(analysis, facts, value.term)) {
					return *most + value.offset + value.spread;
				}
				return std::nullopt;
			}
			if (value.at_most_term.has_value()) {
				if (auto most = upper_bound(analysis, facts, value.at_most_term->first)) {
					const int64_t through = *most + value.at_most_term->second;
					return value.at_most.has_value() ? std::min(*value.at_most, through) : through;
				}
			}
			return value.at_most;
		}

		/*
		 * An integer division's divisor, as its operator at where divides by it, converted to type: recorded (Analysis::divisors)
		 * as proven at least 1, so it can't be 0, and also at most what type holds, so it can't be -1 either. Of a type
		 * narrower than 64 bits, one bigger than the type holds could become 0 as it's converted, so being at least 1
		 * isn't enough. Each time where is reached what's proven may be less, and the least is kept. While working out
		 * what holds around a loop, nothing's recorded, as what's known there isn't settled yet.
		 */
		void note_divisor(Analysis& analysis, const Facts& facts, const ast::Node* where, const Value& divisor, TypeInfo const* type) {
			if (analysis.divisors == nullptr || analysis.quiet > 0) {
				return;
			}
			int level = 0;
			TypeInfo const* integer = base(type);
			if (integer != nullptr && TypeInfoVariant::INTEGER == integer->variant && divisor.known
				&& proves(analysis, facts, ZERO, divisor.term, divisor.offset - 1)) {
				const uint64_t bits = 8 * integer->size;
				const int64_t largest = bits >= 64 ? std::numeric_limits<int64_t>::max()
					: is_unsigned(integer) ? (int64_t{ 1 } << bits) - 1 : (int64_t{ 1 } << (bits - 1)) - 1;
				const std::optional<int64_t> most = most_of(analysis, facts, divisor);
				level = most.has_value() && *most <= largest ? 2 : bits >= 64 ? 1 : 0;
			}
			auto [entry, added] = analysis.divisors->emplace(where, level);
			if (!added) {
				entry->second = std::min(entry->second, level);
			}
		}

		/*
		 * A return, or the end of a body, while working out what a function leaves in memory it's given (LeftBound): for
		 * each count or field it writes, the least and the most it is, and how far it is from each integer parameter's
		 * value on entry and from its own, at most as tightly as at every return before.
		 */
		void record_left(Analysis& analysis, const Facts& facts) {
			if (analysis.left_candidates.empty() || !facts.reachable) {
				return;
			}
			std::vector<Term> wanted;
			std::vector<std::optional<Term>> anchors;
			for (size_t j = 0; j < analysis.entries.size() && j < analysis.function->input.size(); ++j) {
				const bool integer = analysis.entries[j].has_value() && is_variant(analysis.function->input[j].type, TypeInfoVariant::INTEGER);
				anchors.push_back(integer ? analysis.entries[j] : std::nullopt);
				if (integer) {
					wanted.push_back(*analysis.entries[j]);
				}
			}
			for (const Analysis::LeftCandidate& candidate : analysis.left_candidates) {
				wanted.push_back(candidate.now);
				wanted.push_back(candidate.entry);
			}
			const Closure closure = close(analysis, facts, wanted);
			if (closure.contradiction) {
				return;
			}
			// b - a <= the least c known, or none
			auto distance = [&](Term a, Term b) -> std::optional<int64_t> {
				const int64_t c = closure.distance[closure.index.at(a)][closure.index.at(b)];
				return c < UNBOUNDED ? std::optional<int64_t>(c) : std::nullopt;
			};
			auto negated = [](std::optional<int64_t> c) {
				return c.has_value() ? std::optional<int64_t>(-*c) : std::nullopt;
			};
			auto looser = [](std::optional<int64_t> a, std::optional<int64_t> b, bool most) -> std::optional<int64_t> {
				if (!a.has_value() || !b.has_value()) {
					return std::nullopt;
				}
				return most ? std::max(*a, *b) : std::min(*a, *b);
			};
			const bool first = !analysis.left_seen;
			analysis.left_seen = true;
			for (size_t i = 0; i < analysis.left_candidates.size(); ++i) {
				const Analysis::LeftCandidate& candidate = analysis.left_candidates[i];
				LeftBound here;
				here.parameter = candidate.parameter;
				here.term = candidate.term;
				here.most = distance(ZERO, candidate.now);
				here.least = negated(distance(candidate.now, ZERO));
				// Its own value on entry, then each integer parameter's
				here.anchors.push_back(LeftAnchor{ std::nullopt, negated(distance(candidate.now, candidate.entry)),
					distance(candidate.entry, candidate.now) });
				for (size_t j = 0; j < anchors.size(); ++j) {
					if (anchors[j].has_value()) {
						here.anchors.push_back(LeftAnchor{ j, negated(distance(candidate.now, *anchors[j])),
							distance(*anchors[j], candidate.now) });
					}
				}
				if (first) {
					analysis.left_bounds.push_back(std::move(here));
					continue;
				}
				LeftBound& bound = analysis.left_bounds[i];
				bound.most = looser(bound.most, here.most, true);
				bound.least = looser(bound.least, here.least, false);
				for (size_t k = 0; k < bound.anchors.size(); ++k) {
					bound.anchors[k].lo = looser(bound.anchors[k].lo, here.anchors[k].lo, false);
					bound.anchors[k].hi = looser(bound.anchors[k].hi, here.anchors[k].hi, true);
				}
			}
		}

		/*
		 * Whether a body may return other than by return or its end, which what it leaves isn't worked out for: by ?,
		 * or_return, or with a defer, which runs after what's known at a return.
		 */
		bool leaves_early(const ast::Node* node) {
			if (ast::NodeType::FUNCTION == node->node_type) {
				return false;
			}
			if (ast::NodeType::DEFER == node->node_type
				|| (ast::NodeType::UNARY_OPERATOR == node->node_type && TokenType::SYM_QUESTION == node->value.type)
				|| (ast::NodeType::BINARY_OPERATOR == node->node_type && TokenType::KEYWORD_OR_RETURN == node->value.type)) {
				return true;
			}
			for (const ast::Node* child : node->children) {
				if (leaves_early(child)) {
					return true;
				}
			}
			return false;
		}

		/*
		 * A return, while working out the function's result's bound: the most every return so far gives, and whether each
		 * is at most each array parameter's count, as its local's count term, which a caller knows of what it passes
		 */
		void record_return(Analysis& analysis, const Facts& facts, const Value& value) {
			// Whether every return is at least 0, which a signed result's callers can't know from its type
			const bool nonnegative = value.nonnegative || (value.known && value.offset >= 0 && analysis.terms[value.term].nonnegative)
				|| (value.known && proves(analysis, facts, ZERO, value.term, value.offset));
			analysis.return_nonnegative = (!analysis.returns_seen || analysis.return_nonnegative) && nonnegative;
			const std::optional<int64_t> most = most_of(analysis, facts, value);
			analysis.return_most = !analysis.returns_seen ? most
				: analysis.return_most.has_value() && most.has_value() ? std::optional<int64_t>(std::max(*analysis.return_most, *most))
				: std::nullopt;
			analysis.returns_seen = true;
			for (size_t k = 0; k < analysis.return_within.size() && k < analysis.checked.parameters.size(); ++k) {
				if (!analysis.return_within[k]) {
					continue;
				}
				bool within = false;
				if (k < analysis.entries.size() && analysis.entries[k].has_value()) {
					const Term count = *analysis.entries[k];
					within = value.known ? proves(analysis, facts, value.term, count, -(value.offset + value.spread))
						: value.at_most_term.has_value()
							&& proves(analysis, facts, value.at_most_term->first, count, -value.at_most_term->second);
				}
				analysis.return_within[k] = within;
			}
		}

		/*
		 * A return of a result with a count (is_counted), while working out what that count is: the least and the most every
		 * return's is, and whether each is exactly each parameter's value or count on entry, which a caller knows of what
		 * it passes. A count is never less than 0.
		 */
		void record_count(Analysis& analysis, const Facts& facts, const Value& count) {
			std::optional<int64_t> least = 0;
			if (count.known && ZERO == count.term) {
				least = count.offset;
			}
			else if (count.known) {
				if (auto lower = lower_bound(analysis, facts, count.term)) {
					least = std::max<int64_t>(*lower + count.offset, 0);
				}
			}
			const std::optional<int64_t> most = most_of(analysis, facts, count);
			const bool first = !analysis.returns_seen;
			analysis.count_least = first ? least : std::optional<int64_t>(std::min(*analysis.count_least, *least));
			analysis.count_most = first ? most
				: analysis.count_most.has_value() && most.has_value() ? std::optional<int64_t>(std::max(*analysis.count_most, *most))
				: std::nullopt;
			analysis.returns_seen = true;
			for (size_t k = 0; k < analysis.count_equal.size(); ++k) {
				if (!analysis.count_equal[k]) {
					continue;
				}
				bool equal = false;
				if (k < analysis.entries.size() && analysis.entries[k].has_value() && count.known && 0 == count.spread) {
					const Term entry = *analysis.entries[k];
					equal = proves(analysis, facts, count.term, entry, -count.offset) && proves(analysis, facts, entry, count.term, count.offset);
				}
				analysis.count_equal[k] = equal;
			}
		}

		Chain evaluate_chain(Analysis& analysis, Facts& facts, ast::Node* node);

		/*
		 * Which of a call's arguments is given for a parameter, by the parameter's place: by where the checker put each,
		 * or in order when none's named; none when that can't be told.
		 */
		std::optional<size_t> given_in(const CheckedBody& checked, const ast::Node* paren, const std::vector<ast::Node*>& arguments,
			size_t parameter) {

			std::optional<size_t> given;
			auto split = checked.argument_parameters.find(paren);
			if (split != checked.argument_parameters.end()) {
				for (size_t j = 0; j < split->second.size(); ++j) {
					if (split->second[j] == parameter) {
						given = j;
					}
				}
			}
			else if (parameter < arguments.size()) {
				bool named = false;
				for (const ast::Node* argument : arguments) {
					named = named || (ast::NodeType::BINARY_OPERATOR == argument->node_type && is_assign(argument));
				}
				if (!named) {
					given = parameter;
				}
			}
			return given.has_value() && *given < arguments.size() ? given : std::nullopt;
		}

		std::optional<size_t> given_for(const Analysis& analysis, const ast::Node* paren, const std::vector<ast::Node*>& arguments,
			size_t parameter) {

			return given_in(analysis.checked, paren, arguments, parameter);
		}

		// What's given, without the name of a named argument.
		ast::Node* given_value(ast::Node* argument) {
			if (ast::NodeType::BINARY_OPERATOR == argument->node_type && is_assign(argument) && argument->children.size() == 2) {
				return argument->children[1];
			}
			return argument;
		}

		/*
		 * What a pointer given to a call points to, as a chain with a path: &x for x, or a pointer local p for p^. None for
		 * anything else, like a pointer a call gives or one to an element at an index that isn't a constant or a local.
		 */
		std::optional<Chain> pointee_chain(Analysis& analysis, const Facts& facts, ast::Node* argument) {
			argument = given_value(argument);
			Facts reading = facts;
			Chain chain;
			++analysis.quiet;
			if (ast::NodeType::UNARY_OPERATOR == argument->node_type && TokenType::SYM_AMPERSAND == argument->value.type
				&& argument->children.size() == 1) {
				chain = evaluate_chain(analysis, reading, argument->children[0]);
			}
			else if (ast::NodeType::IDENTIFIER == argument->node_type) {
				chain = evaluate_chain(analysis, reading, argument);
				if (is_variant(chain.type, TypeInfoVariant::POINTER) && chain.local != nullptr && !chain.pathless) {
					enter_pointee(chain.footprint, chain.type);
					chain.type = static_cast<TypeInfoPointer const*>(base(chain.type))->base_type;
					chain.path += "^";
				}
				else {
					chain.pathless = true;
				}
			}
			else {
				chain.pathless = true;
			}
			--analysis.quiet;
			if (chain.local == nullptr || chain.pathless) {
				return std::nullopt;
			}
			return chain;
		}

		/*
		 * The caller's term for a count or field a call leaves, by its path from what a pointer it's given points to
		 * (ParamWrite::term): a local's own count or value when the pointer is to the local itself, else a path's.
		 */
		Term left_term(Analysis& analysis, const Chain& pointee, const std::string& term) {
			const bool field = term.ends_with('#');
			// What it reads: through each member its path names, as evaluate_steps steps into them, and a count's header
			std::optional<Footprint> footprint = pointee.footprint;
			TypeInfo const* type = pointee.type;
			for (size_t at = 0; at < term.size() && footprint.has_value();) {
				if (term[at] != '.') {
					break;
				}
				const size_t end = term.find_first_of("@.#", at + 1);
				const std::string name = term.substr(at + 1, (end == std::string::npos ? term.size() : end) - at - 1);
				at = term.find_first_of(".#", at + 1);
				at = at == std::string::npos ? term.size() : at;
				TypeInfo const* holder = base(type);
				if (holder == nullptr || TypeInfoVariant::STRUCT != holder->variant) {
					footprint.reset();
					break;
				}
				auto structure = static_cast<TypeInfoStruct const*>(holder);
				type = nullptr;
				for (const StructMember& member : structure->members) {
					if (!member.is_using && member.member_type != nullptr && text_of(member.name) == name) {
						type = member.member_type;
						step_into(*footprint, "S" + text_of(structure->name) + "." + (structure->is_union ? std::string("*") : name), type);
						break;
					}
				}
				if (type == nullptr) {
					footprint.reset();
				}
			}
			if (!field) {
				footprint = stepped(footprint, "hdr.count", BUILTIN_usize);
			}
			if (pointee.path.empty() && term.empty()) {
				const Term count = term_for(analysis, TermKind::COUNT, pointee.local, "", true);
				if (footprint.has_value() && !analysis.terms[count].footprint.has_value()) {
					analysis.terms[count].footprint = footprint;
				}
				return count;
			}
			if (pointee.path.empty() && term == "#") {
				return local_term(analysis, pointee.local, pointee.type);
			}
			return path_term(analysis, pointee, pointee.path + term, !field, footprint);
		}

		/*
		 * A call's writes forgotten (CallWrites): what it writes by type, and through each pointer parameter, where the
		 * caller gave a path to a local's memory (pointee_chain), what's written there, so another part of what that
		 * local reaches in place, like the other array of a struct both are in, is kept. A part whose path goes on
		 * through a pointer may be anything of its type, as may what's reached from another local.
		 */
		void forget_writes(Analysis& analysis, Facts& facts, const CallWrites& writes, const ast::Node* paren,
			const std::vector<ast::Node*>& arguments) {

			if (writes.all.empty()) {
				return;
			}
			if (writes.writes_anything() || writes.through.empty()) {
				forget_memory(analysis, facts, writes.all);
				return;
			}
			struct Mapped {
				const ParamWrite* write;
				std::optional<Chain> pointee;
			};
			std::vector<Mapped> mapped;
			for (const ParamWrite& write : writes.through) {
				const std::optional<size_t> given = given_for(analysis, paren, arguments, write.parameter);
				mapped.push_back(Mapped{ &write,
					given.has_value() ? pointee_chain(analysis, facts, arguments[*given]) : std::nullopt });
			}
			std::function<bool(Term)> changed = [&](Term term) -> bool {
				if (ZERO == term) {
					return false;
				}
				const TermInfo& info = analysis.terms[term];
				if (TermKind::SUM == info.kind) {
					auto parts = analysis.sums.find(term);
					return parts == analysis.sums.end() || changed(parts->second.first) || changed(parts->second.second);
				}
				if (may_change(analysis, term, writes.other)) {
					return true;
				}
				for (const Mapped& each : mapped) {
					if (each.pointee.has_value() && info.local == each.pointee->local) {
						const std::string written = each.pointee->path + each.write->path;
						if (TermKind::PATH == info.kind && disjoint_paths(info.path, written, true)) {
							continue;
						}
						if (touches(each.write->effects, info.footprint)) {
							return true;
						}
					}
					if (may_change(analysis, term, each.write->effects)) {
						return true;
					}
				}
				return false;
			};
			forget(analysis, facts, changed);
		}

		// The terms the facts say anything of.
		std::set<Term> spoken_of(const Facts& facts) {
			std::set<Term> terms;
			for (const auto& [pair, c] : facts.bounds) {
				terms.insert(pair.first);
				terms.insert(pair.second);
			}
			terms.erase(ZERO);
			return terms;
		}

		// A call's writes forgotten (forget_writes), and each term it left nothing known of recorded as its doing.
		void forget_call(Analysis& analysis, Facts& facts, const CallWrites& writes, const ast::Node* paren,
			const Declaration* callee, const std::vector<ast::Node*>& arguments) {

			if (writes.all.empty() || !facts.reachable) {
				forget_writes(analysis, facts, writes, paren, arguments);
				return;
			}
			const std::set<Term> before = spoken_of(facts);
			forget_writes(analysis, facts, writes, paren, arguments);
			const std::set<Term> after = spoken_of(facts);
			for (Term term : before) {
				if (!after.contains(term)) {
					facts.forgotten[term] = ForgottenBy{ paren, callee };
				}
			}
		}

		/*
		 * What a call to a function with a checked body leaves in memory it's given (LeftBound), once every body's checked:
		 * for each count or field, through what's given for its parameter (pointee_chain), a term of the call's own,
		 * bounded as the function's returns are, by constants, by what's given for an integer parameter, and by the
		 * caller's term as it is before the call. After what the call writes is forgotten, the caller's term is that one.
		 */
		std::vector<LeftChange> left_before(Analysis& analysis, Facts& facts, const CheckedNode* found, const ast::Node* paren,
			const std::vector<ast::Node*>& arguments, const std::vector<Value>& values) {

			std::vector<LeftChange> changes;
			if (analysis.summaries == nullptr || found == nullptr || found->called_declaration == nullptr || !facts.reachable) {
				return changes;
			}
			const ResultBound bound = result_of(*analysis.summaries, found->called_declaration);
			for (size_t i = 0; i < bound.left.size(); ++i) {
				const LeftBound& left = bound.left[i];
				const std::optional<size_t> given = given_for(analysis, paren, arguments, left.parameter);
				if (!given.has_value()) {
					continue;
				}
				const std::optional<Chain> pointee = pointee_chain(analysis, facts, arguments[*given]);
				if (!pointee.has_value()) {
					continue;
				}
				const Term term = left_term(analysis, *pointee, left.term);
				const Term after = term_for(analysis, TermKind::LOCAL, paren, std::format("left {}", i), !left.term.ends_with('#'));
				forget(facts, [&](Term each) { return each == after; });
				if (left.most.has_value()) {
					add(facts, after, ZERO, *left.most);
				}
				if (left.least.has_value()) {
					add(facts, ZERO, after, -*left.least);
				}
				for (const LeftAnchor& anchor : left.anchors) {
					// From lo to hi more than what it's about: value, from term + offset to that and spread more
					Value about;
					if (anchor.parameter.has_value()) {
						const std::optional<size_t> at = given_for(analysis, paren, arguments, *anchor.parameter);
						if (!at.has_value() || *at >= values.size()) {
							continue;
						}
						about = values[*at];
					}
					else {
						about = of_term(term);
					}
					if (!about.known) {
						continue;
					}
					if (anchor.hi.has_value()) {
						add(facts, after, about.term, about.offset + about.spread + *anchor.hi);
					}
					if (anchor.lo.has_value()) {
						add(facts, about.term, after, -(about.offset + *anchor.lo));
					}
				}
				changes.push_back(LeftChange{ term, after });
			}
			return changes;
		}

		/*
		 * A call's integer result, from what the function's returns are proven to be (result_of): at most a constant, and
		 * at most the count of what it's given for an array parameter, when that's a constant, a local's count, or
		 * anything the call can't have changed, by what it may write.
		 */
		void call_result(Analysis& analysis, const Facts& facts, const CheckedNode* found, const ast::Node* paren,
			const std::vector<ast::Node*>& arguments, const Effects& effects, Value& result) {

			const ResultBound bound = result_of(*analysis.summaries, found->called_declaration);
			if (!bound.known) {
				return;
			}
			if (bound.most.has_value()) {
				result.at_most = result.at_most.has_value() ? std::min(*result.at_most, *bound.most) : *bound.most;
			}
			if (bound.parameter.has_value()) {
				const std::optional<size_t> given = given_for(analysis, paren, arguments, *bound.parameter);
				if (given.has_value()) {
					Facts reading = facts;
					const CheckedNode* argument = found_at(analysis, arguments[*given]);
					const bool integer = argument != nullptr && is_variant(argument->type, TypeInfoVariant::INTEGER);
					const Value count = integer ? evaluate(analysis, reading, arguments[*given])
						: count_of(analysis, evaluate_chain(analysis, reading, arguments[*given]));
					if (count.known && 0 == count.spread) {
						// What the call can't have changed: a constant, or what nothing it may write reaches
						const bool kept = ZERO == count.term || !may_change(analysis, count.term, effects);
						if (ZERO == count.term) {
							result.at_most = result.at_most.has_value() ? std::min(*result.at_most, count.offset) : count.offset;
						}
						else if (kept) {
							result.at_most_term = std::make_pair(count.term, count.offset);
						}
						// What the call may have changed: at most what that was at most, as it was read for the call
						else if (auto most = most_of(analysis, reading, count)) {
							result.at_most = result.at_most.has_value() ? std::min(*result.at_most, *most) : *most;
						}
					}
				}
			}
			result.nonnegative = result.nonnegative || bound.nonnegative || is_unsigned(found->type);
		}

		/*
		 * The count of a call's result, for a view, a dynamic array or a string (is_counted), from what every return's is
		 * proven to be (result_of): what's given for a parameter it equals, as read before the call, when the call can't
		 * have changed that; else a term of the call's own, at least and at most what every return's is, and what that
		 * argument was at least and at most. None when nothing's known of it.
		 */
		std::optional<Value> call_count(Analysis& analysis, Facts& facts, const Facts& before, const CheckedNode* found,
			const ast::Node* paren, const std::vector<ast::Node*>& arguments, const Effects& effects) {

			const ResultBound bound = result_of(*analysis.summaries, found->called_declaration);
			if (!bound.counted) {
				return std::nullopt;
			}
			std::optional<int64_t> least = bound.count_least;
			std::optional<int64_t> most = bound.count_most;
			if (bound.count_parameter.has_value()) {
				if (const std::optional<size_t> given = given_for(analysis, paren, arguments, *bound.count_parameter)) {
					Facts reading = before;
					// An integer parameter, by the function's own type, which an untyped literal given for it has none of
					TypeInfoFunction const* signature = found->called;
					const bool integer = signature != nullptr && *bound.count_parameter < signature->input.size()
						&& is_variant(signature->input[*bound.count_parameter].type, TypeInfoVariant::INTEGER);
					const Value count = integer ? evaluate(analysis, reading, arguments[*given])
						: count_of(analysis, evaluate_chain(analysis, reading, arguments[*given]));
					if (count.known && 0 == count.spread && (ZERO == count.term || !may_change(analysis, count.term, effects))) {
						return count;
					}
					// What it may have changed: what it was at least and at most, as it was read for the call
					if (count.known && 0 == count.spread) {
						if (auto lower = lower_bound(analysis, reading, count.term)) {
							least = std::max(least.value_or(0), *lower + count.offset);
						}
					}
					if (auto upper = most_of(analysis, reading, count)) {
						most = most.has_value() ? std::min(*most, *upper) : *upper;
					}
				}
			}
			if (!most.has_value() && least.value_or(0) <= 0) {
				return std::nullopt;
			}
			const Term result = term_for(analysis, TermKind::LOCAL, paren, "count", true);
			forget_local(analysis, facts, paren);
			add(facts, ZERO, result, -least.value_or(0));
			if (most.has_value()) {
				add(facts, result, ZERO, *most);
			}
			return of_term(result);
		}

		// Whether a value is proven at most a constant, as a store to a field with #at_most needs.
		bool fits(const Analysis& analysis, const Facts& facts, const Value& value, int64_t most) {
			if (value.known) {
				return proves(analysis, facts, value.term, ZERO, most - value.offset - value.spread);
			}
			if (value.at_most.has_value() && *value.at_most <= most) {
				return true;
			}
			// At most a term that's itself at most this, like a - b for a count a
			return value.at_most_term.has_value()
				&& proves(analysis, facts, value.at_most_term->first, ZERO, most - value.at_most_term->second);
		}

		// x <= y + k, for every value x and y can be: x at its most, y at its least.
		void at_most(Facts& facts, const Value& x, const Value& y, int64_t k) {
			add(facts, x.term, y.term, y.offset + k - x.offset - x.spread);
		}

		// From x op y: what holds of their terms. A value spread over a range gives what holds for all of it.
		void compare_values(Analysis& analysis, Facts& facts, TokenType op, const Value& left, const Value& right);

		// left op right, and the same of any sum in it as itself, like at + i < count about at + i.
		void compare(Analysis& analysis, Facts& facts, TokenType op, const Value& left, const Value& right) {
			compare_values(analysis, facts, op, left, right);
			if (left.sum.has_value() || right.sum.has_value()) {
				compare_values(analysis, facts, op, as_sum(left), as_sum(right));
			}
		}

		void compare_values(Analysis& analysis, Facts& facts, TokenType op, const Value& left, const Value& right) {
			// x + c wraps for x near the top of its range, so it only says something about a bounded x
			if ((left.known && left.offset + left.spread > 0 && !is_bounded(analysis, facts, left.term))
				|| (right.known && right.offset + right.spread > 0 && !is_bounded(analysis, facts, right.term))) {
				return;
			}
			if (!left.known || !right.known) {
				// Still something: x < limit, when only x is known
				if (left.known && !right.known && right.at_most.has_value()
					&& (TokenType::SYM_LT == op || TokenType::OPERATOR_LESS_THAN_OR_EQUAL == op)) {
					at_most(facts, left, constant(*right.at_most), TokenType::SYM_LT == op ? -1 : 0);
				}
				return;
			}
			// What's compared against, for widening a loop's bounds to (thresholds): a step either side, either way
			if (is_comparison(op)) {
				const int64_t between = right.offset - left.offset;
				if (between > -UNBOUNDED / 2 && between < UNBOUNDED / 2) {
					for (int64_t step = -1; step <= 1; ++step) {
						analysis.thresholds.insert(between + step);
						analysis.thresholds.insert(-(between + step));
					}
				}
			}
			// left < right: left at its least is below right at its most, so left.term + l <= right.term + r + spread - 1
			auto least = [](Value value) {
				value.spread = 0;
				return value;
			};
			auto most = [](Value value) {
				value.offset += value.spread;
				value.spread = 0;
				return value;
			};
			if (TokenType::SYM_LT == op) {
				at_most(facts, least(left), most(right), -1);
			}
			else if (TokenType::OPERATOR_LESS_THAN_OR_EQUAL == op) {
				at_most(facts, least(left), most(right), 0);
			}
			else if (TokenType::SYM_GT == op) {
				at_most(facts, least(right), most(left), -1);
			}
			else if (TokenType::OPERATOR_GREATER_THAN_OR_EQUAL == op) {
				at_most(facts, least(right), most(left), 0);
			}
			else if (TokenType::OPERATOR_EQUAL == op) {
				at_most(facts, least(left), most(right), 0);
				at_most(facts, least(right), most(left), 0);
			}
			else if (TokenType::OPERATOR_NOT_EQUAL == op && 0 == left.spread && 0 == right.spread) {
				// Not equal, and known to be at least (or at most) the other: past it
				const int64_t l = left.offset;
				const int64_t r = right.offset;
				const Term a = left.term;
				const Term b = right.term;
				if (proves(analysis, facts, b, a, l - r)) {
					add(facts, b, a, l - r - 1);
				}
				else if (proves(analysis, facts, a, b, r - l)) {
					add(facts, a, b, r - l - 1);
				}
			}
		}

		TokenType negated(TokenType op) {
			if (TokenType::SYM_LT == op) {
				return TokenType::OPERATOR_GREATER_THAN_OR_EQUAL;
			}
			if (TokenType::OPERATOR_LESS_THAN_OR_EQUAL == op) {
				return TokenType::SYM_GT;
			}
			if (TokenType::SYM_GT == op) {
				return TokenType::OPERATOR_LESS_THAN_OR_EQUAL;
			}
			if (TokenType::OPERATOR_GREATER_THAN_OR_EQUAL == op) {
				return TokenType::SYM_LT;
			}
			if (TokenType::OPERATOR_EQUAL == op) {
				return TokenType::OPERATOR_NOT_EQUAL;
			}
			return TokenType::OPERATOR_EQUAL;
		}

		ast::Node* unwrapped(ast::Node* node) {
			while (ast::NodeType::PAREN_GROUP == node->node_type && node->children.size() == 1) {
				node = node->children[0];
			}
			return node;
		}

		bool is_difference(const ast::Node* node) {
			return ast::NodeType::BINARY_OPERATOR == node->node_type && TokenType::OPERATOR_MINUS == node->value.type
				&& node->children.size() == 2;
		}

		// x op y as y op' x
		TokenType mirrored(TokenType op) {
			if (TokenType::SYM_LT == op) {
				return TokenType::SYM_GT;
			}
			if (TokenType::SYM_GT == op) {
				return TokenType::SYM_LT;
			}
			if (TokenType::OPERATOR_LESS_THAN_OR_EQUAL == op) {
				return TokenType::OPERATOR_GREATER_THAN_OR_EQUAL;
			}
			if (TokenType::OPERATOR_GREATER_THAN_OR_EQUAL == op) {
				return TokenType::OPERATOR_LESS_THAN_OR_EQUAL;
			}
			return op;
		}

		/*
		 * A comparison with a difference of two terms on one side and a constant on the other, like
		 * count - at >= 16: as at + 16 <= count, when at is known to be at most count (and, for signed
		 * integers, at least 0), so the difference doesn't wrap. Nothing when it isn't one.
		 */
		std::optional<std::pair<Facts, Facts>> difference_condition(Analysis& analysis, const Facts& facts, ast::Node* node) {
			ast::Node* left_node = unwrapped(node->children[0]);
			ast::Node* right_node = unwrapped(node->children[1]);
			const bool on_left = is_difference(left_node);
			if (!on_left && !is_difference(right_node)) {
				return std::nullopt;
			}
			ast::Node* minus = on_left ? left_node : right_node;
			const CheckedNode* operand = found_at(analysis, minus->children[0]);
			const bool unsigned_operands = operand != nullptr && is_unsigned(operand->type);
			Facts after = facts;
			Value a;
			Value b;
			Value c;
			if (on_left) {
				a = evaluate(analysis, after, minus->children[0]);
				b = evaluate(analysis, after, minus->children[1]);
				c = evaluate(analysis, after, right_node);
			}
			else {
				c = evaluate(analysis, after, left_node);
				a = evaluate(analysis, after, minus->children[0]);
				b = evaluate(analysis, after, minus->children[1]);
			}
			// a - b op c, with the difference on the left
			const TokenType op = on_left ? node->value.type : mirrored(node->value.type);
			Facts when_true = after;
			Facts when_false = after;
			const bool constant_c = c.known && ZERO == c.term && 0 == c.spread && std::abs(c.offset) < LARGEST_COUNT;
			if (constant_c && a.known && b.known && ZERO != b.term && below(analysis, after, b, a, 0)
				&& (unsigned_operands || at_least_zero(analysis, after, b))) {
				Value shifted = b;
				shifted.offset += c.offset;
				compare(analysis, when_true, op, a, shifted);
				compare(analysis, when_false, negated(op), a, shifted);
				return std::make_pair(when_true, when_false);
			}
			// Otherwise as any other comparison
			const Value difference = combine(analysis, after, TokenType::OPERATOR_MINUS, a, b, unsigned_operands);
			compare(analysis, when_true, op, difference, c);
			compare(analysis, when_false, negated(op), difference, c);
			return std::make_pair(when_true, when_false);
		}

		// What's known where a condition is true, and where it's false.
		// A chain whose last step is a call, like expect(t, i < n, ""): what it calls, and the arguments it's given.
		struct FinalCall {
			const CheckedNode* found;
			ast::Node* paren;
			std::vector<ast::Node*> arguments;
		};

		std::optional<FinalCall> final_call(const Analysis& analysis, ast::Node* node) {
			if (ast::NodeType::IDENTIFIER != node->node_type || node->children.empty()) {
				return std::nullopt;
			}
			const CheckedNode* head = head_of(analysis, node);
			if (head == nullptr) {
				return std::nullopt;
			}
			std::optional<FinalCall> last;
			for (size_t i = head->next; i < node->children.size(); ++i) {
				ast::Node* child = node->children[i];
				std::vector<ast::Node*> arguments;
				while (i + 1 < node->children.size() && !is_postfix_marker(node->children[i + 1])) {
					arguments.push_back(node->children[++i]);
				}
				last.reset();
				if (ast::NodeType::PAREN_GROUP == child->node_type) {
					if (arguments.empty() && !child->children.empty()) {
						arguments.assign(child->children.begin(), child->children.end());
					}
					const CheckedNode* found = found_at(analysis, child);
					if (found != nullptr && found->called != nullptr && found->called_declaration != nullptr) {
						last = FinalCall{ found, child, std::move(arguments) };
					}
				}
			}
			return last;
		}

		/*
		 * What's known once a call to a function with a guard (ResultBound::guard) has succeeded: what was given for that
		 * parameter was true when it was called, and then what the call writes is forgotten. None for any other.
		 */
		std::optional<Facts> guarded(Analysis& analysis, const Facts& facts, ast::Node* node) {
			if (analysis.summaries == nullptr) {
				return std::nullopt;
			}
			const std::optional<FinalCall> call = final_call(analysis, node);
			if (!call.has_value()) {
				return std::nullopt;
			}
			const ResultBound bound = result_of(*analysis.summaries, call->found->called_declaration);
			if (!bound.guard.has_value()) {
				return std::nullopt;
			}
			const std::optional<size_t> given = given_for(analysis, call->paren, call->arguments, *bound.guard);
			if (!given.has_value()) {
				return std::nullopt;
			}
			Facts held = condition(analysis, facts, call->arguments[*given]).first;
			evaluate(analysis, held, node);
			return held;
		}

		// A float literal's value, or an integer literal's, either maybe negated, like -0.5; none for anything else.
		std::optional<double> float_literal(const ast::Node* node) {
			bool negated = false;
			if (ast::NodeType::UNARY_OPERATOR == node->node_type && TokenType::OPERATOR_MINUS == node->value.type
				&& node->children.size() == 1) {
				negated = true;
				node = node->children[0];
			}
			if (ast::NodeType::LITERAL != node->node_type) {
				return std::nullopt;
			}
			std::string text(std::string_view(*node->value.value));
			std::erase(text, '_');
			double value = 0;
			if (TokenType::LITERAL_FLOATING_POINT == node->value.type) {
				char* end = nullptr;
				value = std::strtod(text.c_str(), &end);
				if (end == text.c_str() || *end != '\0' || !std::isfinite(value)) {
					return std::nullopt;
				}
			}
			else if (int64_t whole = 0; TokenType::LITERAL_INTEGER == node->value.type && parse_integer(text, whole)) {
				value = static_cast<double>(whole);
			}
			else {
				return std::nullopt;
			}
			return negated ? -value : value;
		}

		/*
		 * A float converted to an integer, which saturates and makes NaN 0 (llvm.fptosi.sat and fptoui.sat), towards 0:
		 * from base's clamp(x, low, high) or min(x, high) with literal bounds, at most high, and from clamp with a low
		 * above -1, or into an unsigned type, at least 0. Unknown for anything else.
		 */
		Value float_cast(const Analysis& analysis, ast::Node* operand, TypeInfo const* target) {
			Value result;
			result.nonnegative = is_unsigned(target);
			const std::optional<FinalCall> call = final_call(analysis, operand);
			const Declaration* called = call.has_value() ? call->found->called_declaration : nullptr;
			if (called != nullptr && called->generic != nullptr) {
				called = called->generic;
			}
			if (called == nullptr || called->package_path != builtin_package()) {
				return result;
			}
			for (const ast::Node* argument : call->arguments) {
				if (ast::NodeType::BINARY_OPERATOR == argument->node_type && is_assign(argument)) {
					return result;
				}
			}
			std::optional<double> low;
			std::optional<double> high;
			if (is_text(called->name, "clamp") && call->arguments.size() == 3) {
				low = float_literal(call->arguments[1]);
				high = float_literal(call->arguments[2]);
			}
			else if (is_text(called->name, "min") && call->arguments.size() == 2) {
				high = float_literal(call->arguments[1]);
				if (!high.has_value()) {
					high = float_literal(call->arguments[0]);
				}
			}
			if (low.has_value() && *low > -1.0) {
				result.nonnegative = true;
			}
			// Towards 0, so 255.9 is 255; one below 0 only bounds an unsigned result, which is then 0
			if (high.has_value() && *high < 4.0e18 && (*high >= 0.0 || result.nonnegative)) {
				result.at_most = *high >= 0.0 ? static_cast<int64_t>(*high) : 0;
			}
			return result;
		}

		std::pair<Facts, Facts> condition(Analysis& analysis, const Facts& facts, ast::Node* node) {
			if (ast::NodeType::PAREN_GROUP == node->node_type && node->children.size() == 1) {
				return condition(analysis, facts, node->children[0]);
			}
			if (ast::NodeType::UNARY_OPERATOR == node->node_type && TokenType::OPERATOR_NOT == node->value.type && !node->children.empty()) {
				auto [when_true, when_false] = condition(analysis, facts, node->children[0]);
				return { when_false, when_true };
			}
			if (node->children.empty() && TokenType::KEYWORD_TRUE == node->value.type) {
				return { facts, unreachable() };
			}
			if (node->children.empty() && TokenType::KEYWORD_FALSE == node->value.type) {
				return { unreachable(), facts };
			}
			// A bool local, as a term: 1 when it's true, 0 when it's false
			if (ast::NodeType::IDENTIFIER == node->node_type && node->children.empty()) {
				const CheckedNode* head = head_of(analysis, node);
				const CheckedNode* found = head != nullptr ? head : found_at(analysis, node);
				if (found != nullptr && found->local != nullptr && is_variant(found->type, TypeInfoVariant::BOOLEAN)) {
					const Term term = local_term(analysis, found->local, found->type);
					Facts when_true = facts;
					Facts when_false = facts;
					add(when_true, ZERO, term, -1);
					add(when_false, term, ZERO, 0);
					return { when_true, when_false };
				}
			}
			// A call that gives true only when what it's given for a parameter was, like expect(t, i < n, "")
			if (std::optional<Facts> held = guarded(analysis, facts, node)) {
				Facts otherwise = facts;
				evaluate(analysis, otherwise, node);
				return { *held, otherwise };
			}
			if (ast::NodeType::BINARY_OPERATOR == node->node_type && node->children.size() == 2) {
				const TokenType op = node->value.type;
				if (TokenType::OPERATOR_AND == op) {
					auto [left_true, left_false] = condition(analysis, facts, node->children[0]);
					auto [right_true, right_false] = condition(analysis, left_true, node->children[1]);
					return { right_true, join(analysis, left_false, right_false) };
				}
				if (TokenType::OPERATOR_OR == op) {
					auto [left_true, left_false] = condition(analysis, facts, node->children[0]);
					auto [right_true, right_false] = condition(analysis, left_false, node->children[1]);
					return { join(analysis, left_true, right_true), right_false };
				}
				if (is_comparison(op)) {
					if (auto split = difference_condition(analysis, facts, node)) {
						return *split;
					}
					Facts after = facts;
					const Value left = evaluate(analysis, after, node->children[0]);
					const Value right = evaluate(analysis, after, node->children[1]);
					Facts when_true = after;
					Facts when_false = after;
					compare(analysis, when_true, op, left, right);
					compare(analysis, when_false, negated(op), left, right);
					return { when_true, when_false };
				}
			}
			Facts after = facts;
			evaluate(analysis, after, node);
			return { after, after };
		}

		/*
		 * A return, while working out whether the function's result has a guard: whether each bool parameter was true on
		 * entry wherever this succeeds. A bool succeeds when it's true; an optional or a result unless it's null or
		 * .Error(...), and a call with a guard only when that held.
		 */
		void record_guard(Analysis& analysis, const Facts& facts, ast::Node* value) {
			Facts success;
			if (!is_fallible(analysis.function->output[0].type)) {
				success = condition(analysis, facts, value).first;
			}
			else if ((ast::NodeType::ENUM_SHORTHAND == value->node_type && is_text(value->value.value, "Error"))
				|| (value->children.empty() && TokenType::KEYWORD_NULL == value->value.type)) {
				success = unreachable();
			}
			else if (std::optional<Facts> held = guarded(analysis, facts, value)) {
				success = *held;
			}
			else {
				success = facts;
			}
			for (size_t k = 0; k < analysis.guard_holds.size(); ++k) {
				if (analysis.guard_holds[k]) {
					analysis.guard_holds[k] = !success.reachable
						|| (analysis.flags[k].has_value() && proves(analysis, success, ZERO, *analysis.flags[k], -1));
				}
			}
		}

		// ---------------------------------------------------------------------------------------------
		// Statements

		// What a loop's body may change: the locals it assigns anywhere in it, and what it writes or calls may write.
		struct Changes {
			std::unordered_set<const void*> locals;
			Effects effects;
		};

		// The locals a statement assigns anywhere in it, and what it may write, by its stores and calls.
		void assigned_in(Analysis& analysis, ast::Node* node, Changes& changed) {
			if (is_assignment(node)) {
				std::vector<ast::Node*> targets;
				ast::Node* left = node->children[0];
				if (ast::NodeType::LIST == left->node_type) {
					targets.assign(left->children.begin(), left->children.end());
				}
				else {
					targets.push_back(left);
				}
				for (ast::Node* target : targets) {
					const CheckedNode* head = head_of(analysis, target);
					const CheckedNode* found = head != nullptr ? head : found_at(analysis, target);
					// An element or field through a view, a pointer or a string is memory elsewhere, not the local
					const bool elsewhere = found != nullptr && !target->children.empty()
						&& (is_variant(found->type, TypeInfoVariant::POINTER) || is_variant(found->type, TypeInfoVariant::STRING)
							|| (is_variant(found->type, TypeInfoVariant::ARRAY) && !static_count(found->type).has_value()));
					if (found != nullptr && found->local != nullptr && !elsewhere) {
						changed.locals.insert(found->local);
					}
					if (!target->children.empty()) {
						changed.effects.merge(store_effects(analysis.checked, target));
					}
				}
			}
			// A call, which the checker recorded with what it calls
			if (ast::NodeType::PAREN_GROUP == node->node_type) {
				const CheckedNode* found = found_at(analysis, node);
				if (found != nullptr && found->called != nullptr) {
					const std::vector<ast::Node*> arguments(node->children.begin(), node->children.end());
					changed.effects.merge(call_effects(analysis.checked, found, arguments, analysis.effects));
				}
			}
			for (ast::Node* child : node->children) {
				assigned_in(analysis, child, changed);
			}
		}

		bool changes(const Analysis& analysis, const Changes& changed, Term term) {
			if (ZERO == term) {
				return false;
			}
			const TermInfo& info = analysis.terms[term];
			if (TermKind::SUM == info.kind) {
				auto parts = analysis.sums.find(term);
				return parts == analysis.sums.end() || changes(analysis, changed, parts->second.first)
					|| changes(analysis, changed, parts->second.second);
			}
			return changed.locals.contains(info.local) || may_change(analysis, term, changed.effects);
		}

		/*
		 * What still holds at a loop's head after going around once more: each fact the head had that
		 * coming back around (back) gives at least as tightly. Facts are only ever dropped, so going
		 * around again and again ends.
		 */
		Facts widen(const Analysis& analysis, const Facts& head, const Facts& back, bool loosen) {
			if (!back.reachable) {
				return head;
			}
			std::vector<Term> terms;
			for (const auto& [pair, c] : head.bounds) {
				terms.push_back(pair.first);
				terms.push_back(pair.second);
			}
			const Closure closure = close(analysis, back, terms);
			if (closure.contradiction) {
				return head;
			}
			Facts result;
			result.reachable = head.reachable;
			result.forgotten = head.forgotten;
			result.forgotten.insert(back.forgotten.begin(), back.forgotten.end());
			for (const auto& [pair, c] : head.bounds) {
				// a - b <= c holds coming back around at most as loosely as again
				const int64_t again = closure.distance[closure.index.at(pair.second)][closure.index.at(pair.first)];
				if (again <= c) {
					result.bounds[pair] = c;
				}
				/*
				 * One that comes back looser is loosened: the first few times to what came back, like i <= n - 1
				 * becoming i <= n; after that, to the nearest constant the body compares against that's at least as
				 * loose, so a counter kept below a fixed array's count of 40 goes on to n <= 39, then 40, where it holds,
				 * rather than a step each time around until it's dropped. One past every threshold is dropped.
				 * Thresholds only rise, and are finitely many, so this ends.
				 */
				else if (again < UNBOUNDED) {
					if (loosen) {
						add_unless_typed(analysis, result, pair.first, pair.second, again);
					}
					else if (auto threshold = analysis.thresholds.lower_bound(again); threshold != analysis.thresholds.end()) {
						add_unless_typed(analysis, result, pair.first, pair.second, *threshold);
					}
				}
			}
			return result;
		}

		/*
		 * Whether a term is of a value that's gone: of a local a definition made whose block the walk has left
		 * (Analysis::scope), or indexed by one, or a sum of such a term. Its value can't be read again before it's
		 * defined again, which forgets what was known of it.
		 */
		bool is_gone(const Analysis& analysis, Term term) {
			if (ZERO == term) {
				return false;
			}
			auto gone = [&](const void* local) {
				return local != nullptr && analysis.declared.contains(local) && !analysis.in_scope.contains(local);
			};
			const TermInfo& info = analysis.terms[term];
			if (TermKind::SUM == info.kind) {
				auto parts = analysis.sums.find(term);
				return parts != analysis.sums.end() && (is_gone(analysis, parts->second.first) || is_gone(analysis, parts->second.second));
			}
			if (gone(info.local)) {
				return true;
			}
			auto indexes = analysis.indexed_by.find(term);
			if (indexes != analysis.indexed_by.end()) {
				for (const void* local : indexes->second) {
					if (gone(local)) {
						return true;
					}
				}
			}
			return false;
		}

		/*
		 * Walks a loop: around(head, breaks) goes around once from what's known at its head, and gives
		 * what's known coming back to it. First, quietly, what holds every time around; then once more,
		 * reporting, from that. Gives that head, with breaks set from the last time around.
		 *
		 * The head starts as everything the facts before imply, written out, so that what still holds of it is kept as
		 * such (widen) even when what implied it doesn't, like i <= n from i = 0 and n's being a count: between the
		 * terms they speak of, and every term the loop mentions, which going around once quietly makes the first time the
		 * loop's walked (Analysis::made_terms_of), and later ones don't make anew. But not one of a
		 * value that's gone (is_gone), like a local the loop's body defines, which the body defines again before it's
		 * read, or a local of a block the walk has left; nor what the terms' types give (implied_by_types). Writing
		 * those out made each of a switch's cases' locals a term of every proof in the loop around it, and each proof
		 * cubic in how many cases there are.
		 */
		Facts walk_around(Analysis& analysis, const ast::Node* loop, const Facts& before,
			const std::function<Facts(const Facts& head, std::vector<Facts>& breaks)>& around, std::vector<Facts>& breaks) {

			Facts head = before;
			if (head.reachable) {
				if (analysis.made_terms_of.insert(loop).second) {
					std::vector<Facts> ignored;
					++analysis.quiet;
					around(before, ignored);
					--analysis.quiet;
				}
				const std::set<Term> spoken = spoken_of(before);
				std::vector<Term> kept;
				for (Term term = 1; term < analysis.terms.size(); ++term) {
					if (spoken.contains(term) || !is_gone(analysis, term)) {
						kept.push_back(term);
					}
				}
				const Closure closure = close(analysis, before, kept);
				if (!closure.contradiction) {
					for (size_t i = 0; i < closure.terms.size(); ++i) {
						for (size_t j = 0; j < closure.terms.size(); ++j) {
							if (i != j && closure.distance[i][j] < UNBOUNDED) {
								add_unless_typed(analysis, head, closure.terms[j], closure.terms[i], closure.distance[i][j]);
							}
						}
					}
				}
			}
			for (size_t times = 0; times < 64 && head.reachable; ++times) {
				std::vector<Facts> ignored;
				++analysis.quiet;
				const Facts back = around(head, ignored);
				--analysis.quiet;
				Facts next = widen(analysis, head, back, times < 4);
				if (next.bounds == head.bounds) {
					break;
				}
				head = std::move(next);
			}
			around(head, breaks);
			return head;
		}

		void walk_definition(Analysis& analysis, Facts& facts, ast::Node* definition) {
			std::vector<ast::Node*> names;
			ast::Node* names_node = definition->children[0];
			if (ast::NodeType::LIST == names_node->node_type) {
				names.assign(names_node->children.begin(), names_node->children.end());
			}
			else {
				names.push_back(names_node);
			}
			ast::Node* value_node = definition_value(definition);
			if (value_node != nullptr && ast::NodeType::FUNCTION == value_node->node_type) {
				return;
			}
			for (ast::Node* name : names) {
				if (!is_wildcard(name) && analysis.in_scope.insert(name).second) {
					analysis.declared.insert(name);
					analysis.scope.push_back(name);
				}
			}
			Value value;
			Chain chain;
			if (value_node != nullptr && ast::NodeType::UNINITIALIZED != value_node->node_type) {
				if (ast::NodeType::IDENTIFIER == value_node->node_type) {
					chain = evaluate_chain(analysis, facts, value_node);
					value = chain.value;
				}
				else {
					value = evaluate(analysis, facts, value_node);
				}
			}
			else if (names.size() == 1 && value_node == nullptr) {
				// A variable without a value starts at zero; one declared --- as whatever was there
				value = constant(0);
			}
			if (names.size() != 1 || is_wildcard(names[0])) {
				return;
			}
			const CheckedNode* found = found_at(analysis, names[0]);
			if (found == nullptr) {
				return;
			}
			forget_local(analysis, facts, names[0]);
			if (is_variant(found->type, TypeInfoVariant::INTEGER) || ValueKind::UNTYPED_INTEGER == found->kind) {
				const Term term = local_term(analysis, names[0], found->type);
				add_value_equal(analysis, facts, term, value);
			}
			else if (is_indexable(type_as_indexed(*found)) && value_node != nullptr && ast::NodeType::LITERAL == value_node->node_type
				&& TokenType::LITERAL_STRING == value_node->value.type) {
				// A string literal's count is its length
				add_equal(facts, term_for(analysis, TermKind::COUNT, names[0], "", true), ZERO,
					static_cast<int64_t>(ast::string_value(value_node).size()));
			}
			else if (is_indexable(type_as_indexed(*found)) && !static_count(found->type).has_value() && value_node != nullptr
				&& ast::NodeType::IDENTIFIER == value_node->node_type && is_indexable(chain.type)) {
				// A copy of an array or view: the same count
				const Term count = term_for(analysis, TermKind::COUNT, names[0], "", true);
				const Value from = count_of(analysis, chain);
				if (from.known && 0 == from.spread) {
					add_equal(facts, count, from.term, from.offset);
				}
			}
		}

		void walk_assignment(Analysis& analysis, Facts& facts, ast::Node* node) {
			ast::Node* left = node->children[0];
			ast::Node* right = node->children[1];
			if (is_assignment(right)) {
				walk_assignment(analysis, facts, right);
				right = right->children[0];
			}
			std::vector<ast::Node*> targets;
			if (ast::NodeType::LIST == left->node_type) {
				targets.assign(left->children.begin(), left->children.end());
			}
			else {
				targets.push_back(left);
			}
			const Value value = evaluate(analysis, facts, right);
			const TokenType op = node->value.type;
			// x /= d and the like divide by d converted to x's type
			if ((TokenType::OPERATOR_ASSIGN_DIV == op || TokenType::OPERATOR_ASSIGN_MOD == op || TokenType::OPERATOR_ASSIGN_REMAINDER == op)
				&& targets.size() == 1) {
				const CheckedNode* head = head_of(analysis, targets[0]);
				const CheckedNode* target = head != nullptr && targets[0]->children.empty() ? head : found_at(analysis, targets[0]);
				note_divisor(analysis, facts, node, value, target != nullptr ? target->type : nullptr);
			}
			for (ast::Node* target : targets) {
				if (is_wildcard(target)) {
					continue;
				}
				const CheckedNode* head = head_of(analysis, target);
				const CheckedNode* found = head != nullptr ? head : found_at(analysis, target);
				const bool plain_local = target->children.empty() && found != nullptr && found->local != nullptr;
				if (!plain_local) {
					// A field, an element or through a pointer: the target's indexes are checked
					const Chain chain = evaluate_chain(analysis, facts, target);
					// A field with #at_most given a value: proven at most that, before the store forgets anything
					if (chain.at_most.has_value() && is_assign(node) && !fits(analysis, facts, value, *chain.at_most)) {
						report(analysis, target, std::format(
							"it's #at_most({}), and what it's given isn't proven to be: check it against that first",
							*chain.at_most), ErrorCode::E4048);
					}
					/*
					 * An integer field reached from a local, like array.count, is a term of its own,
					 * which this store changes in a way that's known: added to, or given a constant or
					 * a local's value. Everything else through memory may have changed with it.
					 */
					const bool field = targets.size() == 1 && chain.value.known && ZERO != chain.value.term && 0 == chain.value.offset
						&& 0 == chain.value.spread && TermKind::PATH == analysis.terms[chain.value.term].kind;
					const Term stored = field ? chain.value.term : ZERO;
					/*
					 * Made smaller by what's at least 0 and at most it, so it can't wrap: still at most what it was, which a
					 * field with #at_most then is, whatever's taken away
					 */
					const bool shrinks = field && TokenType::OPERATOR_ASSIGN_SUB == op && at_least_zero(analysis, facts, value)
						&& value.known && proves(analysis, facts, value.term, stored, -(value.offset + value.spread));
					const bool moved = field && (TokenType::OPERATOR_ASSIGN_ADD == op || TokenType::OPERATOR_ASSIGN_SUB == op)
						&& value.known && ZERO == value.term && 0 == value.spread;
					if (moved) {
						shift(analysis, facts, stored, TokenType::OPERATOR_ASSIGN_ADD == op ? value.offset : -value.offset);
					}
					// Added to or the like: what it is now, proven at most its #at_most
					if (chain.at_most.has_value() && !is_assign(node) && !shrinks
						&& !(moved && proves(analysis, facts, stored, ZERO, *chain.at_most))) {
						report(analysis, target, std::format(
							"it's #at_most({}), and what it becomes isn't proven to be: check it against that first",
							*chain.at_most), ErrorCode::E4048);
					}
					// What it writes, by its last step (store_effects)
					const Effects written = store_effects(analysis.checked, target);
					auto changed = [&](Term term) {
						if (moved && term == stored) {
							return false;
						}
						const TermInfo& info = analysis.terms[term];
						/*
						 * Another field of what the same local reaches, whose bytes the store's can't be, its index
						 * proven, like holder.count across holder.name[i] = byte; not one that goes on through a
						 * pointer from where they part, which may lead back to what's stored, as a struct's pointer
						 * to itself does
						 */
						const bool pathed = chain.local != nullptr && !chain.pathless;
						const void* store_local = pathed ? chain.local : chain.within_local;
						const std::string& store_path = pathed ? chain.path : chain.within;
						if (TermKind::PATH == info.kind && term != stored && store_local != nullptr && !store_path.empty()
							&& info.local == store_local && disjoint_paths(info.path, store_path, true)) {
							return false;
						}
						/*
						 * A store inside a local itself, a struct's field or a fixed array's element, through no pointer, and
						 * a local whose address isn't taken: nothing reached through a pointer is that memory
						 */
						const bool in_place = store_local != nullptr && store_path.find('^') == std::string::npos
							&& !analysis.address_taken.contains(store_local);
						if (in_place && info.local != store_local) {
							return false;
						}
						/*
						 * Otherwise, a path through the same local where it reads what's written, and anything memory can
						 * change (may_change) where what it reads may be what's written: only what the store's type says
						 * may overlap it, like nothing but elements of its type for an element
						 */
						const bool same_local = found != nullptr && found->local != nullptr && TermKind::PATH == info.kind
							&& info.local == found->local;
						return (same_local && touches(written, info.footprint)) || may_change(analysis, term, written);
					};
					forget(analysis, facts, changed);
					// The value it's given, when that's a constant or a local, which the store didn't change
					if (field && is_assign(node) && value.known
						&& (ZERO == value.term || (TermKind::LOCAL == analysis.terms[value.term].kind && !changed(value.term)))) {
						forget(analysis, facts, [&](Term term) { return term == stored; });
						add_value_equal(analysis, facts, stored, value);
					}
					continue;
				}
				const void* local = found->local;
				const bool integer = is_variant(found->type, TypeInfoVariant::INTEGER);
				const Term term = local_term(analysis, local, found->type);
				const bool single = targets.size() == 1;
				if (integer && single && (TokenType::OPERATOR_ASSIGN_ADD == op || TokenType::OPERATOR_ASSIGN_SUB == op)
					&& value.known && ZERO == value.term) {
					forget_indexed_by(analysis, facts, local);
					shift(analysis, facts, term, TokenType::OPERATOR_ASSIGN_ADD == op ? value.offset : -value.offset);
					continue;
				}
				if (integer && single && is_assign(node) && value.known && value.term == term && 0 == value.spread) {
					forget_indexed_by(analysis, facts, local);
					shift(analysis, facts, term, value.offset);
					continue;
				}
				forget_local(analysis, facts, local);
				if (integer && single && is_assign(node)) {
					add_value_equal(analysis, facts, term, value);
				}
			}
		}

		void walk_for(Analysis& analysis, Facts& facts, ast::Node* node) {
			std::vector<ast::Node*> names;
			ast::Node* iterable = nullptr;
			ast::Node* body = nullptr;
			bool after_in = false;
			for (ast::Node* child : node->children) {
				const ast::NodeType type = child->node_type;
				if (ast::NodeType::IN == type) {
					after_in = true;
				}
				else if (!after_in) {
					names.push_back(child);
				}
				else if (ast::NodeType::BLOCK == type) {
					body = child;
				}
				else if (ast::NodeType::DIRECTIVE != type && iterable == nullptr) {
					iterable = child;
				}
			}
			if (iterable == nullptr || body == nullptr) {
				return;
			}
			Value low = constant(0);
			Value high;
			bool inclusive = false;
			if (is_range(iterable)) {
				inclusive = TokenType::OPERATOR_RANGE_INCLUSIVE == iterable->value.type;
				low = evaluate(analysis, facts, iterable->children[0]);
				high = evaluate(analysis, facts, iterable->children[1]);
			}
			else {
				Chain collection = ast::NodeType::IDENTIFIER == iterable->node_type ? evaluate_chain(analysis, facts, iterable) : Chain{};
				if (ast::NodeType::IDENTIFIER != iterable->node_type) {
					evaluate(analysis, facts, iterable);
					collection.pathless = true;
				}
				if (is_variant(collection.type, TypeInfoVariant::POINTER)) {
					enter_pointee(collection.footprint, collection.type);
					collection.type = static_cast<TypeInfoPointer const*>(base(collection.type))->base_type;
					collection.path += "^";
				}
				high = count_of(analysis, collection);
			}
			Changes changed;
			assigned_in(analysis, body, changed);
			// The index: from low, below high (or at most it), unless the body changes what they're made of
			ast::Node* index_name = is_range(iterable) ? (names.empty() ? nullptr : names[0]) : (names.size() > 1 ? names[1] : nullptr);
			const CheckedNode* index_found = index_name != nullptr && !is_wildcard(index_name) ? found_at(analysis, index_name) : nullptr;
			std::optional<Term> index;
			if (index_found != nullptr) {
				TypeInfo* index_type = is_range(iterable) ? index_found->type : BUILTIN_usize;
				index = local_term(analysis, index_name, index_type);
			}
			// The bounds are worked out once, before the loop: a term the body changes isn't one any more
			auto unchanged = [&](const Value& bound) {
				return bound.known && 0 == bound.spread && !changes(analysis, changed, bound.term);
			};
			Facts before = facts;
			if (index.has_value()) {
				forget(analysis, before, [&](Term term) { return term == *index; });
			}
			/*
			 * An end the body changes is still what it was when the loop began, which the range was worked out from: a term
			 * of its own, equal to it then, so for i in 0..<list.count keeps i below the count it started with, and that
			 * the count is still that until the body changes it
			 */
			std::optional<Term> high_then;
			if (index.has_value() && high.known && 0 == high.spread && ZERO != high.term && !unchanged(high)) {
				high_then = term_for(analysis, TermKind::LOCAL, node, "end", analysis.terms[high.term].nonnegative);
				forget(analysis, before, [&](Term term) { return term == *high_then; });
				add_value_equal(analysis, before, *high_then, high);
			}
			auto around = [&](const Facts& head, std::vector<Facts>& breaks) {
				Facts entry = head;
				if (index.has_value()) {
					if (unchanged(low)) {
						add(entry, low.term, *index, -low.offset);
					}
					if (unchanged(high)) {
						add(entry, *index, high.term, high.offset - (inclusive ? 0 : 1));
					}
					else if (high_then.has_value()) {
						add(entry, *index, *high_then, -(inclusive ? 0 : 1));
					}
					else if (!high.known && high.at_most.has_value()) {
						add(entry, *index, ZERO, *high.at_most - (inclusive ? 0 : 1));
					}
				}
				analysis.loops.push_back(LoopFrame{});
				walk_block(analysis, entry, body);
				LoopFrame frame = std::move(analysis.loops.back());
				analysis.loops.pop_back();
				breaks = std::move(frame.breaks);
				Facts back = entry;
				for (const Facts& each : frame.continues) {
					back = join(analysis, back, each);
				}
				// The index is the next one's next time
				if (index.has_value()) {
					forget(analysis, back, [&](Term term) { return term == *index; });
				}
				return back;
			};
			std::vector<Facts> breaks;
			Facts after = walk_around(analysis, node, before, around, breaks);
			for (const Facts& each : breaks) {
				after = join(analysis, after, each);
			}
			facts = after;
		}

		void walk_loop(Analysis& analysis, Facts& facts, ast::Node* node) {
			for (ast::Node* child : node->children) {
				if (ast::NodeType::WITH_CLAUSE == child->node_type) {
					for (ast::Node* list : child->children) {
						for (ast::Node* statement : list->children) {
							walk_statement(analysis, facts, statement);
						}
					}
				}
			}
			ast::Node* condition_node = nullptr;
			ast::Node* body = nullptr;
			for (ast::Node* child : node->children) {
				if (ast::NodeType::WHILE_CLAUSE == child->node_type && !child->children.empty()) {
					condition_node = child->children[0];
				}
				else if (ast::NodeType::BLOCK == child->node_type) {
					body = child;
				}
			}
			// The condition is checked before each time around
			Facts exit = unreachable();
			auto around = [&](const Facts& head, std::vector<Facts>& breaks) {
				Facts entry = head;
				exit = unreachable();
				if (condition_node != nullptr) {
					auto [when_true, when_false] = condition(analysis, head, condition_node);
					entry = when_true;
					exit = when_false;
				}
				analysis.loops.push_back(LoopFrame{});
				if (body != nullptr) {
					walk_block(analysis, entry, body);
				}
				LoopFrame frame = std::move(analysis.loops.back());
				analysis.loops.pop_back();
				breaks = std::move(frame.breaks);
				Facts back = entry;
				for (const Facts& each : frame.continues) {
					back = join(analysis, back, each);
				}
				return back;
			};
			std::vector<Facts> breaks;
			walk_around(analysis, node, facts, around, breaks);
			for (const Facts& each : breaks) {
				exit = join(analysis, exit, each);
			}
			facts = exit;
		}

		ast::Node* else_of(ast::Node* if_node) {
			ast::Node* otherwise = if_node->children.size() > 2 ? if_node->children[2] : nullptr;
			if (otherwise != nullptr && ast::NodeType::ELSE == otherwise->node_type && !otherwise->children.empty()) {
				otherwise = otherwise->children[0];
			}
			return otherwise;
		}

		void walk_if(Analysis& analysis, Facts& facts, ast::Node* node) {
			auto [when_true, when_false] = condition(analysis, facts, node->children[0]);
			walk_block(analysis, when_true, node->children[1]);
			ast::Node* otherwise = else_of(node);
			if (otherwise != nullptr) {
				if (ast::NodeType::IF == otherwise->node_type) {
					walk_if(analysis, when_false, otherwise);
				}
				else {
					walk_block(analysis, when_false, otherwise);
				}
			}
			facts = join(analysis, when_true, when_false);
		}

		std::vector<ast::Node*> entries_of(ast::Node* node, bool cases) {
			std::vector<ast::Node*> result;
			for (ast::Node* list : node->children) {
				if (ast::NodeType::LIST != list->node_type) {
					continue;
				}
				for (ast::Node* entry : list->children) {
					if (!entry->children.empty() && (!cases || ast::NodeType::SWITCH_CASE == entry->node_type)) {
						result.push_back(entry);
					}
				}
			}
			return result;
		}

		// Whether a #fall_through follows a switch's case, so the case after it runs next.
		bool falls_through(ast::Node* node, ast::Node* entry) {
			for (ast::Node* list : node->children) {
				if (ast::NodeType::LIST != list->node_type) {
					continue;
				}
				for (size_t i = 0; i + 1 < list->children.size(); ++i) {
					if (list->children[i] == entry) {
						return ast::NodeType::DIRECTIVE == list->children[i + 1]->node_type
							&& is_text(list->children[i + 1]->value.value, "#fall_through");
					}
				}
			}
			return false;
		}

		void walk_match(Analysis& analysis, Facts& facts, ast::Node* node, bool cases) {
			evaluate(analysis, facts, node->children[0]);
			Facts after = unreachable();
			if (cases) {
				LoopFrame frame;
				frame.is_switch = true;
				analysis.loops.push_back(frame);
			}
			// What the case before a #fall_through ends with goes into the next case, not after the switch
			Facts fell = unreachable();
			for (ast::Node* entry : entries_of(node, cases)) {
				Facts arm = facts;
				for (size_t i = 0; i + 1 < entry->children.size(); ++i) {
					ast::Node* pattern = entry->children[i];
					if (ast::NodeType::IDENTIFIER != pattern->node_type && ast::NodeType::ENUM_SHORTHAND != pattern->node_type
						&& !is_wildcard(pattern)) {
						evaluate(analysis, arm, pattern);
					}
				}
				arm = join(analysis, arm, fell);
				fell = unreachable();
				ast::Node* outcome = entry->children.back();
				if (ast::NodeType::BLOCK == outcome->node_type) {
					walk_block(analysis, arm, outcome);
				}
				else {
					walk_statement(analysis, arm, outcome);
				}
				if (cases && falls_through(node, entry)) {
					fell = arm;
				}
				else {
					after = join(analysis, after, arm);
				}
			}
			after = join(analysis, after, fell);
			if (cases) {
				LoopFrame frame = std::move(analysis.loops.back());
				analysis.loops.pop_back();
				for (const Facts& each : frame.breaks) {
					after = join(analysis, after, each);
				}
				// A continue in a switch is the loop's around it
				for (Facts& each : frame.continues) {
					for (auto outer = analysis.loops.rbegin(); outer != analysis.loops.rend(); ++outer) {
						if (!outer->is_switch) {
							outer->continues.push_back(std::move(each));
							break;
						}
					}
				}
				// A switch with no case that matches goes on
				after = join(analysis, after, facts);
			}
			facts = after;
		}

		void walk_statement(Analysis& analysis, Facts& facts, ast::Node* statement) {
			if (!facts.reachable) {
				// Nothing here runs: what it indexes doesn't matter
				return;
			}
			const ast::NodeType type = statement->node_type;
			if (ast::NodeType::DEFINITION == type) {
				walk_definition(analysis, facts, statement);
			}
			else if (is_assignment(statement)) {
				walk_assignment(analysis, facts, statement);
			}
			else if (ast::NodeType::RETURN == type) {
				/*
				 * The values it gives; for a result with a count (is_counted), while working out what that is, the first
				 * one's count, as its chain has it
				 */
				const bool counting = analysis.collecting && analysis.function != nullptr && analysis.function->output.size() == 1
					&& is_counted(analysis.function->output[0].type);
				const Facts at_return = facts;
				std::optional<Value> first;
				std::optional<Value> count;
				std::vector<ast::Node*> given;
				for (ast::Node* child : statement->children) {
					if (ast::NodeType::LIST == child->node_type) {
						given.insert(given.end(), child->children.begin(), child->children.end());
					}
					else {
						given.push_back(child);
					}
				}
				for (ast::Node* each : given) {
					if (counting && !first.has_value() && ast::NodeType::IDENTIFIER == each->node_type) {
						const Chain chain = evaluate_chain(analysis, facts, each);
						count = count_of(analysis, chain);
						first = chain.value;
						continue;
					}
					const Value value = evaluate(analysis, facts, each);
					if (!first.has_value()) {
						first = value;
					}
				}
				if (analysis.collecting && facts.reachable && given.size() == 1 && analysis.function->output.size() == 1
					&& is_guarding(analysis.function->output[0].type)) {
					record_guard(analysis, at_return, given[0]);
				}
				if (counting && facts.reachable) {
					record_count(analysis, facts, count.value_or(Value{}));
				}
				else if (analysis.collecting && facts.reachable) {
					record_return(analysis, facts, first.value_or(Value{}));
				}
				if (analysis.collecting && facts.reachable) {
					record_left(analysis, facts);
				}
				facts = unreachable();
			}
			else if (ast::NodeType::GIVE == type) {
				for (ast::Node* child : statement->children) {
					evaluate(analysis, facts, child);
				}
				for (auto frame = analysis.loops.rbegin(); frame != analysis.loops.rend(); ++frame) {
					if (frame->computes) {
						frame->breaks.push_back(facts);
						break;
					}
				}
				facts = unreachable();
			}
			else if (ast::NodeType::BREAK == type) {
				std::vector<LoopFrame*> breakables = breakables_of(analysis.loops);
				size_t depth = 1;
				if (!statement->children.empty()) {
					const ast::Node* count = statement->children[0];
					depth = ast::NodeType::KEYWORD_ALL == count->node_type ? breakables.size()
						: static_cast<size_t>(std::strtoull(text_of(count->value.value).c_str(), nullptr, 10));
				}
				if (depth >= 1 && depth <= breakables.size()) {
					breakables[breakables.size() - depth]->breaks.push_back(facts);
				}
				facts = unreachable();
			}
			else if (ast::NodeType::CONTINUE == type) {
				for (auto frame = analysis.loops.rbegin(); frame != analysis.loops.rend(); ++frame) {
					if (!frame->is_switch && !frame->computes) {
						frame->continues.push_back(facts);
						break;
					}
				}
				facts = unreachable();
			}
			else if (ast::NodeType::IF == type) {
				walk_if(analysis, facts, statement);
			}
			else if (ast::NodeType::FOR_LOOP == type) {
				walk_for(analysis, facts, statement);
			}
			else if (ast::NodeType::LOOP == type) {
				walk_loop(analysis, facts, statement);
			}
			else if (ast::NodeType::DEFER == type) {
				// It runs when the block ends, when what's known now may not hold
				Facts later;
				for (ast::Node* deferred : statement->children) {
					walk_statement(analysis, later, deferred);
				}
			}
			else if (ast::NodeType::BLOCK == type) {
				walk_block(analysis, facts, statement);
			}
			else if (ast::NodeType::MATCH == type) {
				walk_match(analysis, facts, statement, false);
			}
			else if (ast::NodeType::SWITCH == type) {
				walk_match(analysis, facts, statement, true);
			}
			else if (ast::NodeType::PUSH_CONTEXT == type) {
				for (size_t i = 1; i + 1 < statement->children.size(); ++i) {
					ast::Node* part = statement->children[i];
					if (ast::NodeType::LIST == part->node_type) {
						for (ast::Node* field : part->children) {
							if (field->children.size() == 2) {
								evaluate(analysis, facts, field->children[1]);
							}
						}
					}
					else if (ast::NodeType::KEYWORD_FROM == part->node_type) {
						for (ast::Node* child : part->children) {
							evaluate(analysis, facts, child);
						}
					}
					else {
						evaluate(analysis, facts, part);
					}
				}
				ast::Node* body = statement->children.empty() ? nullptr : statement->children.back();
				if (body != nullptr && ast::NodeType::BLOCK == body->node_type) {
					walk_block(analysis, facts, body);
				}
			}
			else if (ast::NodeType::DIRECTIVE == type) {
				return;
			}
			else if (ends(analysis, facts, statement)) {
				facts = unreachable();
			}
		}

		// A block's statements, and an #if's chosen one's, whose definitions are the block's (Analysis::scope).
		void walk_statements(Analysis& analysis, Facts& facts, ast::Node* block) {
			for (size_t i = 0; i < block->children.size(); ++i) {
				ast::Node* statement = block->children[i];
				if (ast::NodeType::DIRECTIVE == statement->node_type && is_text(statement->value.value, "#if")) {
					std::vector<ast::Node*> chain{ statement };
					while (i + 1 < block->children.size()
						&& ast::NodeType::DIRECTIVE == block->children[i + 1]->node_type
						&& (is_text(block->children[i + 1]->value.value, "#else_if")
							|| is_text(block->children[i + 1]->value.value, "#else"))) {
						chain.push_back(block->children[++i]);
						if (is_text(chain.back()->value.value, "#else")) {
							break;
						}
					}
					const CheckedNode* chosen = found_at(analysis, statement);
					if (chosen != nullptr && chosen->variant < chain.size() && !chain[chosen->variant]->children.empty()) {
						walk_statements(analysis, facts, chain[chosen->variant]->children.back());
					}
					continue;
				}
				walk_statement(analysis, facts, statement);
			}
		}

		// A block: its statements, after which the locals it defined are out of scope.
		void walk_block(Analysis& analysis, Facts& facts, ast::Node* block) {
			const size_t outer = analysis.scope.size();
			walk_statements(analysis, facts, block);
			while (analysis.scope.size() > outer) {
				analysis.in_scope.erase(analysis.scope.back());
				analysis.scope.pop_back();
			}
		}

		// Locals whose address is taken anywhere: &x, &x.field, &x[i].
		void find_address_taken(Analysis& analysis, ast::Node* node) {
			if (ast::NodeType::UNARY_OPERATOR == node->node_type && TokenType::SYM_AMPERSAND == node->value.type && !node->children.empty()) {
				ast::Node* operand = node->children[0];
				const CheckedNode* head = head_of(analysis, operand);
				const CheckedNode* found = head != nullptr ? head : found_at(analysis, operand);
				/*
				 * &x, or a part of x held in the local itself: a struct's field or a static array's
				 * element. Through a pointer, a view or a string, it's memory elsewhere.
				 */
				const bool elsewhere = found != nullptr && !operand->children.empty()
					&& (is_variant(found->type, TypeInfoVariant::POINTER) || is_variant(found->type, TypeInfoVariant::STRING)
						|| (is_variant(found->type, TypeInfoVariant::ARRAY) && !static_count(found->type).has_value()));
				if (found != nullptr && found->local != nullptr && !elsewhere) {
					analysis.address_taken.insert(found->local);
				}
			}
			for (ast::Node* child : node->children) {
				find_address_taken(analysis, child);
			}
		}

		/*
		 * Locals a defer assigns, anywhere in it: x = ..., x += ... and the like, whose target is the local itself. They
		 * change as the defer's block is left, which the walk doesn't follow.
		 */
		void find_deferred_writes(Analysis& analysis, ast::Node* node, bool deferred) {
			const bool inside = deferred || ast::NodeType::DEFER == node->node_type;
			if (inside && is_assignment(node) && !node->children.empty()) {
				ast::Node* target = node->children[0];
				const CheckedNode* head = head_of(analysis, target);
				const CheckedNode* found = head != nullptr ? head : found_at(analysis, target);
				if (found != nullptr && found->local != nullptr) {
					analysis.deferred_writes.insert(found->local);
				}
			}
			for (ast::Node* child : node->children) {
				find_deferred_writes(analysis, child, inside);
			}
		}

	}

	bool check_bounds(const CheckedBody& checked, ast::Node* body, TypeInfoFunction const* type, const std::string& file_path,
		bool reporting, std::unordered_map<const ast::Node*, bool>* nonzero_divisors, std::vector<Declaration*>* wanted) {

		Analysis analysis{ checked, type, file_path, { TermInfo{} }, {}, {}, {}, 0, {}, 0, {}, {} };
		analysis.silent = !reporting;
		std::unordered_map<const ast::Node*, int> divisors;
		analysis.divisors = nonzero_divisors != nullptr ? &divisors : nullptr;
		analysis.wanted = wanted;
		find_address_taken(analysis, body);
		find_deferred_writes(analysis, body, false);
		Facts facts;
		walk_block(analysis, facts, body);
		if (nonzero_divisors != nullptr) {
			for (const auto& [where, level] : divisors) {
				if (level > 0) {
					(*nonzero_divisors)[where] = level == 2;
				}
			}
		}
		return analysis.errors == 0;
	}

	namespace {

		/*
		 * What each function's integer result is proven to be (ResultBound), shared by the threads proving again
		 * (check_pending_bounds), under mutex. Two threads that both meet a call to one not yet worked out both work it
		 * out, neither waiting on the other, which a loop of calls between them could make wait forever; the first one
		 * kept is what both go on with.
		 */
		struct SharedResults {
			std::mutex mutex;
			std::unordered_map<const Declaration*, ResultBound> results;
		};

		/*
		 * What's known of other functions once every body is checked (check_pending_bounds): what each may write, and what
		 * each's integer result is proven to be, worked out from its body when a call to it is first met, and kept. One
		 * for each thread proving again, all with the same shared.
		 */
		struct Summaries {
			const KnownEffects* effects = nullptr;
			std::unordered_map<const Declaration*, const StackCheck*> bodies;
			SharedResults* shared = nullptr;
			/*
			 * Functions whose bodies have errors, so nothing's known of them: they're taken to write nothing, or one error
			 * would have every index a call to it, or through a value, is near reported too, hiding the one that matters
			 */
			std::unordered_set<const Declaration*> failed;
			// Whether what's being proven on this thread asked for the result of one of those, so may fail for want of it
			bool guessed = false;
			/*
			 * Those being worked out on this thread, innermost last; and those found on a loop of calls, which know
			 * nothing of each other's results, so what's known doesn't depend on which was met first
			 */
			std::vector<const Declaration*> working;
			std::unordered_set<const Declaration*> on_loop;
		};

		/*
		 * Prove a body's indexes in bounds, knowing what summaries know; with result, also work out what its returns are
		 * proven to be. Reports only when reporting; returns whether every index was proven.
		 */
		bool prove(const StackCheck& function, Summaries* summaries, bool reporting, ResultBound* result) {
			Analysis analysis{ *function.checked, function.type, function.file_path, { TermInfo{} }, {}, {}, {}, 0, {}, 0, {}, {} };
			analysis.effects = summaries != nullptr ? summaries->effects : nullptr;
			analysis.summaries = summaries;
			analysis.silent = !reporting;
			Facts facts;
			if (result != nullptr) {
				analysis.collecting = true;
				const std::vector<const void*>& parameters = function.checked->parameters;
				analysis.return_within.assign(parameters.size(), true);
				analysis.count_equal.assign(parameters.size(), true);
				analysis.entries.assign(parameters.size(), std::nullopt);
				analysis.flags.assign(parameters.size(), std::nullopt);
				analysis.guard_holds.assign(parameters.size(), false);
				for (size_t k = 0; k < parameters.size() && k < function.type->input.size(); ++k) {
					TypeInfo* type = function.type->input[k].type;
					// Keyed by the parameter's place in the list, which no local is, so nothing the body does forgets it
					const void* place = &parameters[k];
					if (is_variant(type, TypeInfoVariant::INTEGER)) {
						const Term entry = bounded_by_type(analysis, term_for(analysis, TermKind::LOCAL, place, "entry", is_unsigned(type)), type);
						add_equal(facts, entry, local_term(analysis, parameters[k], type), 0);
						analysis.entries[k] = entry;
					}
					else if (is_indexable(type) && !static_count(type).has_value() && !is_variant(type, TypeInfoVariant::POINTER)) {
						const Term entry = term_for(analysis, TermKind::LOCAL, place, "entry", true);
						add_equal(facts, entry, term_for(analysis, TermKind::COUNT, parameters[k], "", true), 0);
						analysis.entries[k] = entry;
					}
					// A bool, 1 for true and 0 for false
					else if (is_variant(type, TypeInfoVariant::BOOLEAN)) {
						const Term flag = term_for(analysis, TermKind::LOCAL, place, "flag", true);
						add(facts, flag, ZERO, 1);
						add_equal(facts, flag, local_term(analysis, parameters[k], type), 0);
						analysis.flags[k] = flag;
						analysis.guard_holds[k] = is_guarding(function.type->output.size() == 1 ? function.type->output[0].type : nullptr);
					}
				}
			}
			// What it writes through its pointer parameters, which it may leave known (LeftBound)
			if (result != nullptr && summaries != nullptr && summaries->effects != nullptr && function.declaration != nullptr
				&& !leaves_early(function.body)) {
				auto known = summaries->effects->functions.find(function.declaration);
				const std::vector<const void*>& parameters = function.checked->parameters;
				if (known != summaries->effects->functions.end() && !known->second.writes_anything()) {
					for (const ParamWrite& write : known->second.through) {
						if (!write.term.has_value() || write.parameter >= parameters.size() || parameters[write.parameter] == nullptr) {
							continue;
						}
						bool seen = false;
						for (const Analysis::LeftCandidate& each : analysis.left_candidates) {
							seen = seen || (each.parameter == write.parameter && each.term == *write.term);
						}
						if (seen || analysis.left_candidates.size() >= 32) {
							continue;
						}
						Chain pointee;
						pointee.local = parameters[write.parameter];
						pointee.path = "^";
						pointee.type = function.type->input[write.parameter].type;
						pointee.footprint = Footprint{};
						enter_pointee(pointee.footprint, pointee.type);
						if (is_variant(pointee.type, TypeInfoVariant::POINTER)) {
							pointee.type = static_cast<TypeInfoPointer const*>(base(pointee.type))->base_type;
						}
						const Term now = left_term(analysis, pointee, *write.term);
						const Term entry = term_for(analysis, TermKind::LOCAL, &parameters[write.parameter], "left " + *write.term,
							!write.term->ends_with('#'));
						add_equal(facts, entry, now, 0);
						analysis.left_candidates.push_back(Analysis::LeftCandidate{ write.parameter, *write.term, now, entry });
					}
				}
			}
			find_address_taken(analysis, function.body);
			find_deferred_writes(analysis, function.body, false);
			walk_block(analysis, facts, function.body);
			if (result != nullptr) {
				// Its end, reached without a return
				record_left(analysis, facts);
				for (const LeftBound& bound : analysis.left_bounds) {
					bool any = bound.least.has_value() || bound.most.has_value();
					for (const LeftAnchor& anchor : bound.anchors) {
						any = any || anchor.lo.has_value() || anchor.hi.has_value();
					}
					if (any) {
						result->left.push_back(bound);
					}
				}
				result->known = analysis.returns_seen;
				result->most = analysis.return_most;
				result->nonnegative = analysis.returns_seen && analysis.return_nonnegative;
				for (size_t k = 0; k < analysis.return_within.size(); ++k) {
					if (analysis.return_within[k]) {
						result->parameter = k;
						break;
					}
				}
				for (size_t k = 0; k < analysis.guard_holds.size(); ++k) {
					if (analysis.guard_holds[k] && analysis.returns_seen) {
						result->guard = k;
						break;
					}
				}
				if (is_counted(function.type->output.size() == 1 ? function.type->output[0].type : nullptr)) {
					result->known = false;
					result->counted = analysis.returns_seen;
					result->count_least = analysis.count_least;
					result->count_most = analysis.count_most;
					for (size_t k = 0; k < analysis.count_equal.size(); ++k) {
						if (analysis.count_equal[k]) {
							result->count_parameter = k;
							break;
						}
					}
				}
			}
			return analysis.errors == 0;
		}

		ResultBound result_of(Summaries& summaries, const Declaration* declaration) {
			{
				std::scoped_lock lock(summaries.shared->mutex);
				if (auto known = summaries.shared->results.find(declaration); known != summaries.shared->results.end()) {
					summaries.guessed = summaries.guessed || known->second.guessed;
					return known->second;
				}
			}
			auto body = summaries.bodies.find(declaration);
			if (body == summaries.bodies.end()) {
				summaries.guessed = summaries.guessed || summaries.failed.contains(declaration);
				return ResultBound{};
			}
			auto calling = std::find(summaries.working.begin(), summaries.working.end(), declaration);
			if (calling != summaries.working.end()) {
				summaries.on_loop.insert(calling, summaries.working.end());
				return ResultBound{};
			}
			const StackCheck& function = *body->second;
			const bool resulting = function.type->output.size() == 1 && (is_variant(function.type->output[0].type, TypeInfoVariant::INTEGER)
				|| is_counted(function.type->output[0].type) || is_guarding(function.type->output[0].type));
			// Or what it leaves in memory it's given: a count or field it writes through a pointer parameter (LeftBound)
			bool leaving = false;
			if (summaries.effects != nullptr) {
				if (auto known = summaries.effects->functions.find(declaration); known != summaries.effects->functions.end()) {
					for (const ParamWrite& write : known->second.through) {
						leaving = leaving || write.term.has_value();
					}
				}
			}
			if (!resulting && !leaving) {
				std::scoped_lock lock(summaries.shared->mutex);
				summaries.shared->results.emplace(declaration, ResultBound{});
				return ResultBound{};
			}
			summaries.working.push_back(declaration);
			ResultBound bound;
			const bool guessed_before = std::exchange(summaries.guessed, false);
			prove(function, &summaries, false, &bound);
			summaries.working.pop_back();
			if (summaries.on_loop.contains(declaration)) {
				bound = ResultBound{};
			}
			bound.guessed = summaries.guessed;
			summaries.guessed = guessed_before || bound.guessed;
			// What another thread kept meanwhile, if it did
			std::scoped_lock lock(summaries.shared->mutex);
			return summaries.shared->results.emplace(declaration, std::move(bound)).first->second;
		}

		// A pointer a body was given, by the parameter's place, and a path in place from what it points to (ParamWrite).
		struct Rooted {
			size_t parameter = 0;
			std::string path;
		};

		// A call to a function with a checked body, and for each of its parameters, what's given when it's Rooted.
		struct CallSite {
			const Declaration* called = nullptr;
			std::vector<std::optional<Rooted>> given;
		};

		// What a body may write, as check_pending_bounds needs it: what it stores outside its own locals, and what it calls.
		struct Writes {
			// Calls in chains, done with their arguments there, which aren't the call's own children
			std::unordered_set<const ast::Node*> chained;
			CallWrites direct;
			std::vector<CallSite> calls;
			// Calls through a function value, by the function's type
			std::vector<std::string> through_values;
			/*
			 * The locals that are a pointer it was given, by the parameter's place: each pointer parameter that's never
			 * assigned nor has its address taken, and each local like it defined as one, through casts or a function that
			 * gives back what it's given (passes), as runtime's resizable(array) does
			 */
			std::unordered_map<const void*, size_t> pointers;
		};

		// The local a name is, as the checker has it, or null.
		const void* local_at(const CheckedBody& checked, const ast::Node* node) {
			if (auto head = checked.heads.find(node); head != checked.heads.end()) {
				return head->second.local;
			}
			auto found = checked.nodes.find(node);
			return found != checked.nodes.end() ? found->second.local : nullptr;
		}

		// What a cast converts, through casts that change nothing but the type.
		const ast::Node* through_casts(const ast::Node* node) {
			while (node != nullptr && ast::NodeType::CAST == node->node_type) {
				const bool automatic = TokenType::KEYWORD_AUTO_CAST == node->value.type || TokenType::SYM_LPAREN == node->value.type;
				if (automatic && node->children.size() == 1) {
					node = node->children[0];
				}
				else if (!automatic && node->children.size() == 2) {
					node = node->children[1];
				}
				else {
					return node;
				}
			}
			return node;
		}

		// The locals a body assigns as a whole or takes the address of, which then may not be what they were given.
		void find_rebound(const CheckedBody& checked, const ast::Node* node, std::unordered_set<const void*>& rebound) {
			if (ast::NodeType::FUNCTION == node->node_type) {
				return;
			}
			if (is_assignment(node) && !node->children.empty()) {
				const ast::Node* left = node->children[0];
				std::vector<const ast::Node*> targets;
				if (ast::NodeType::LIST == left->node_type) {
					targets.assign(left->children.begin(), left->children.end());
				}
				else {
					targets.push_back(left);
				}
				for (const ast::Node* target : targets) {
					if (target->children.empty()) {
						rebound.insert(local_at(checked, target));
					}
				}
			}
			if (ast::NodeType::UNARY_OPERATOR == node->node_type && TokenType::SYM_AMPERSAND == node->value.type
				&& node->children.size() == 1 && node->children[0]->children.empty()) {
				rebound.insert(local_at(checked, node->children[0]));
			}
			for (const ast::Node* child : node->children) {
				find_rebound(checked, child, rebound);
			}
		}

		/*
		 * A store target's or an argument's place, when it's in place from what a pointer the body was given points to
		 * (Writes::pointers): the parameter, the path, as Chain paths spell it after the pointer's ^, and the count or
		 * integer field it changes, when it's one (ParamWrite::term). None through another pointer, an element, or a call.
		 */
		struct RootedPlace {
			Rooted rooted;
			std::optional<std::string> term;
		};

		std::optional<RootedPlace> rooted_place(const CheckedBody& checked, const Writes& writes, const ast::Node* target) {
			auto head = checked.heads.find(target);
			if (head == checked.heads.end() || target->children.empty() || ast::NodeType::IDENTIFIER != target->node_type) {
				return std::nullopt;
			}
			auto pointer = writes.pointers.find(head->second.local);
			if (pointer == writes.pointers.end() || !is_variant(head->second.type, TypeInfoVariant::POINTER)) {
				return std::nullopt;
			}
			RootedPlace place;
			place.rooted.parameter = pointer->second;
			TypeInfo const* container = head->second.type;
			// Before the last step, and what it was taken from and its member's name, for the term
			std::string before;
			TypeInfo const* holder = nullptr;
			std::string member;
			bool first = true;
			for (size_t i = head->second.next; i < target->children.size(); ++i) {
				const ast::Node* child = target->children[i];
				std::vector<const ast::Node*> arguments;
				while (i + 1 < target->children.size() && !is_postfix_marker(target->children[i + 1])) {
					arguments.push_back(target->children[++i]);
				}
				const bool through = is_variant(container, TypeInfoVariant::POINTER);
				// Only the first step goes through the pointer given; every other is in place
				if (through != first) {
					return std::nullopt;
				}
				TypeInfo const* inside = through ? static_cast<TypeInfoPointer const*>(base(container))->base_type : container;
				if (inside == nullptr) {
					return std::nullopt;
				}
				before = place.rooted.path;
				if (ast::NodeType::DOT_ACCESS == child->node_type && !arguments.empty()) {
					auto step = checked.nodes.find(arguments[0]);
					if (step == checked.nodes.end() || step->second.type == nullptr) {
						return std::nullopt;
					}
					member = text_of(arguments[0]->value.value);
					place.rooted.path += "." + member + member_bytes(container, arguments[0]->value.value);
					holder = inside;
					container = step->second.type;
				}
				else if (ast::NodeType::UNARY_OPERATOR == child->node_type && through) {
					member.clear();
					holder = nullptr;
					container = inside;
				}
				else {
					return std::nullopt;
				}
				first = false;
			}
			if (first) {
				return std::nullopt;
			}
			// A header's count is its array's; an integer is a field of its own; a header written whole changes its count
			if (holder != nullptr && is_header(holder)) {
				if (member == "count") {
					place.term = before;
				}
			}
			else if (is_variant(container, TypeInfoVariant::INTEGER)) {
				place.term = place.rooted.path + "#";
			}
			else if (is_header(container)) {
				place.term = place.rooted.path;
			}
			return place;
		}

		// What's given for a pointer parameter, when it's Rooted: a pointer the body was given, or &x for x in place from one.
		std::optional<Rooted> rooted_argument(const CheckedBody& checked, const Writes& writes, ast::Node* argument) {
			argument = given_value(argument);
			if (ast::NodeType::IDENTIFIER == argument->node_type && argument->children.empty()) {
				auto pointer = writes.pointers.find(local_at(checked, argument));
				if (pointer != writes.pointers.end()) {
					return Rooted{ pointer->second, "" };
				}
				return std::nullopt;
			}
			if (ast::NodeType::UNARY_OPERATOR == argument->node_type && TokenType::SYM_AMPERSAND == argument->value.type
				&& argument->children.size() == 1) {
				if (std::optional<RootedPlace> place = rooted_place(checked, writes, argument->children[0])) {
					return place->rooted;
				}
			}
			return std::nullopt;
		}

		/*
		 * The pointers a body was given (Writes::pointers): its pointer parameters, and locals defined as one of them,
		 * through casts or a call to a function that gives back a parameter (passes), in the order they're defined.
		 */
		void find_pointers(const CheckedBody& checked, const ast::Node* node, const std::unordered_set<const void*>& rebound,
			const std::unordered_map<const Declaration*, size_t>& passes, Writes& writes) {

			if (ast::NodeType::FUNCTION == node->node_type) {
				return;
			}
			if (ast::NodeType::DEFINITION == node->node_type && !node->children.empty()
				&& ast::NodeType::LIST != node->children[0]->node_type && !is_wildcard(node->children[0])) {
				const ast::Node* name = node->children[0];
				const void* local = local_at(checked, name);
				auto found = checked.nodes.find(name);
				const ast::Node* value = through_casts(definition_value(const_cast<ast::Node*>(node)));
				if (local != nullptr && !rebound.contains(local) && found != checked.nodes.end()
					&& is_variant(found->second.type, TypeInfoVariant::POINTER) && value != nullptr
					&& ast::NodeType::IDENTIFIER == value->node_type) {
					std::optional<size_t> parameter;
					if (value->children.empty()) {
						if (auto pointer = writes.pointers.find(local_at(checked, value)); pointer != writes.pointers.end()) {
							parameter = pointer->second;
						}
					}
					// f(p), the only step, for f that gives back what it's given for one parameter
					else if (auto head = checked.heads.find(value); head != checked.heads.end() && head->second.next < value->children.size()) {
						const ast::Node* paren = value->children[head->second.next];
						std::vector<ast::Node*> arguments(value->children.begin() + static_cast<std::ptrdiff_t>(head->second.next) + 1,
							value->children.end());
						bool single = ast::NodeType::PAREN_GROUP == paren->node_type;
						for (const ast::Node* argument : arguments) {
							single = single && !is_postfix_marker(argument);
						}
						auto call = checked.nodes.find(paren);
						if (single && call != checked.nodes.end() && call->second.called_declaration != nullptr) {
							auto passed = passes.find(call->second.called_declaration);
							const std::optional<size_t> given = passed != passes.end()
								? given_in(checked, paren, arguments, passed->second) : std::nullopt;
							if (given.has_value()) {
								const std::optional<Rooted> rooted = rooted_argument(checked, writes, arguments[*given]);
								if (rooted.has_value() && rooted->path.empty()) {
									parameter = rooted->parameter;
								}
							}
						}
					}
					if (parameter.has_value()) {
						writes.pointers[local] = *parameter;
					}
				}
			}
			for (const ast::Node* child : node->children) {
				find_pointers(checked, child, rebound, passes, writes);
			}
		}

		/*
		 * Which parameter a function gives back, when its body is only return of one, through casts, as runtime's
		 * resizable(array) is: a local defined as a call to it is that pointer (find_pointers).
		 */
		std::optional<size_t> passed_through(const StackCheck& function) {
			if (function.body == nullptr || function.checked == nullptr || function.body->children.size() != 1) {
				return std::nullopt;
			}
			const ast::Node* statement = function.body->children[0];
			if (ast::NodeType::RETURN != statement->node_type || statement->children.size() != 1) {
				return std::nullopt;
			}
			const ast::Node* value = through_casts(statement->children[0]);
			if (value == nullptr || ast::NodeType::IDENTIFIER != value->node_type || !value->children.empty()) {
				return std::nullopt;
			}
			const void* local = local_at(*function.checked, value);
			const std::vector<const void*>& parameters = function.checked->parameters;
			for (size_t k = 0; k < parameters.size(); ++k) {
				if (parameters[k] == local && local != nullptr) {
					return k;
				}
			}
			return std::nullopt;
		}

		/*
		 * Whether an assignment's target is in the function's own locals: a local, or a field or a fixed array's element of
		 * one, reached without going through a pointer, a view, a string or a call.
		 */
		bool stores_locally(const CheckedBody& checked, ast::Node* target) {
			auto found_of = [&](const ast::Node* node) -> const CheckedNode* {
				auto iter = checked.nodes.find(node);
				return iter == checked.nodes.end() ? nullptr : &iter->second;
			};
			// The local it starts at, as assigned_in finds it
			auto head = checked.heads.find(target);
			const CheckedNode* root = head != checked.heads.end() ? &head->second : found_of(target);
			if (root == nullptr || root->local == nullptr) {
				return false;
			}
			if (target->children.empty()) {
				return true;
			}
			if (head == checked.heads.end()) {
				return false;
			}
			// Each step's container a struct or a fixed array, held in the local itself
			auto in_place = [](TypeInfo const* type) {
				TypeInfo const* held = type != nullptr ? base(type) : nullptr;
				return held != nullptr && (TypeInfoVariant::STRUCT == held->variant
					|| (TypeInfoVariant::ARRAY == held->variant && static_count(held).has_value()));
			};
			TypeInfo const* container = root->type;
			// The steps after the name, as evaluate_chain takes them
			for (size_t i = head->second.next; i < target->children.size(); ++i) {
				ast::Node* child = target->children[i];
				std::vector<ast::Node*> arguments;
				while (i + 1 < target->children.size() && !is_postfix_marker(target->children[i + 1])) {
					arguments.push_back(target->children[++i]);
				}
				const ast::NodeType type = child->node_type;
				if ((ast::NodeType::DOT_ACCESS != type && ast::NodeType::ARRAY_DIMENSION != type) || !in_place(container)) {
					return false;
				}
				ast::Node* where = ast::NodeType::DOT_ACCESS == type && !arguments.empty() ? arguments[0] : child;
				const CheckedNode* step = found_of(where);
				if (step == nullptr) {
					return false;
				}
				container = step->type;
			}
			return true;
		}

		void scan_call(const CheckedBody& checked, ast::Node* node, const std::vector<ast::Node*>& arguments, Writes& writes);

		void scan_writes(const CheckedBody& checked, ast::Node* node, Writes& writes) {
			if (ast::NodeType::FUNCTION == node->node_type) {
				// A function declared inside is one of its own
				return;
			}
			if (ast::NodeType::STRUCT_LITERAL == node->node_type) {
				/*
				 * A field given by name, T.{field = value}, is written as an assignment but stores nothing: the value
				 * goes into the literal. Only the values, and the type before the list, can write.
				 */
				for (ast::Node* child : node->children) {
					if (ast::NodeType::LIST != child->node_type) {
						scan_writes(checked, child, writes);
						continue;
					}
					for (ast::Node* element : child->children) {
						const bool named = ast::NodeType::BINARY_OPERATOR == element->node_type && is_assign(element)
							&& element->children.size() == 2;
						scan_writes(checked, named ? element->children[1] : element, writes);
					}
				}
				return;
			}
			if (is_assignment(node) && !node->children.empty()) {
				ast::Node* left = node->children[0];
				std::vector<ast::Node*> targets;
				if (ast::NodeType::LIST == left->node_type) {
					targets.assign(left->children.begin(), left->children.end());
				}
				else {
					targets.push_back(left);
				}
				for (ast::Node* target : targets) {
					if (is_wildcard(target) || stores_locally(checked, target)) {
						continue;
					}
					// Through a pointer it was given, in place, which a caller keeps apart from the rest (CallWrites)
					if (std::optional<RootedPlace> place = rooted_place(checked, writes, target)) {
						writes.direct.add_through(place->rooted.parameter, place->rooted.path, place->term, store_effects(checked, target));
					}
					else {
						writes.direct.add_other(store_effects(checked, target));
					}
				}
			}
			// A chain's calls, each given what follows its ( up to the next step
			if ((ast::NodeType::IDENTIFIER == node->node_type || ast::NodeType::CAST == node->node_type) && !node->children.empty()) {
				for (size_t i = 0; i < node->children.size(); ++i) {
					ast::Node* child = node->children[i];
					if (ast::NodeType::PAREN_GROUP != child->node_type || !is_postfix_marker(child)) {
						continue;
					}
					std::vector<ast::Node*> arguments;
					while (i + 1 < node->children.size() && !is_postfix_marker(node->children[i + 1])) {
						arguments.push_back(node->children[++i]);
					}
					scan_call(checked, child, arguments, writes);
					writes.chained.insert(child);
				}
			}
			if (ast::NodeType::PAREN_GROUP == node->node_type && !writes.chained.contains(node)) {
				const std::vector<ast::Node*> arguments(node->children.begin(), node->children.end());
				scan_call(checked, node, arguments, writes);
			}
			for (ast::Node* child : node->children) {
				scan_writes(checked, child, writes);
			}
		}

		// A call's writes, given what it's called with.
		void scan_call(const CheckedBody& checked, ast::Node* node, const std::vector<ast::Node*>& arguments, Writes& writes) {
			{
				auto iter = checked.nodes.find(node);
				const CheckedNode* found = iter == checked.nodes.end() ? nullptr : &iter->second;
				/*
				 * A call: of a function with a body, whose writes are worked out with this one's; or of an intrinsic, a
				 * foreign function (call_effects); or through a value, by its type (FunctionValues)
				 */
				// A function trusted to write nothing the program holds values in, which writes nothing here
				const bool trusted = found != nullptr && found->called_declaration != nullptr && found->called_declaration->writes_nothing;
				if (found != nullptr && found->called != nullptr && !trusted) {
					const Declaration* called = found->called_declaration;
					if (called != nullptr && !is_intrinsic(called) && !is_runtime_assert(found) && !found->called->never_returns) {
						// With what's given for each parameter, for what it writes through that
						CallSite site{ called, {} };
						for (size_t k = 0; k < found->called->input.size(); ++k) {
							const std::optional<size_t> given = given_in(checked, node, arguments, k);
							site.given.push_back(given.has_value() ? rooted_argument(checked, writes, arguments[*given]) : std::nullopt);
						}
						writes.calls.push_back(std::move(site));
					}
					else if (called == nullptr && !found->called->never_returns) {
						writes.through_values.push_back(function_identity(found->called));
					}
					else {
						writes.direct.add_other(call_effects(checked, found, arguments, nullptr));
					}
				}
			}
		}


		/*
		 * Where a call through a function value may go (docs/types.md, What a Call Keeps): by function type, each function
		 * named as a value of it anywhere, rather than called where it's named; and the types whose values may come from
		 * outside what's checked, so may be anything: one a cast makes, or one reached by what a function without a checked
		 * body gives, or is given, like a foreign function's callback or a struct of them it fills in.
		 */
		struct FunctionValues {
			std::unordered_map<std::string, std::unordered_set<const Declaration*>> named;
			std::unordered_set<std::string> open;
			// What's been looked through: constants' and defaults' checked values, and types for their fields' defaults
			std::unordered_set<const void*> seen;
			std::unordered_set<TypeInfo const*> types_seen;
			std::unordered_set<TypeInfo const*> reached;
			// Every struct named Allocator that's used, and whether a dynamic array, which holds runtime's, is made of anything
			std::unordered_set<TypeInfo const*> allocators;
			bool makes_arrays = false;
		};

		// A dynamic array, or runtime's struct for one, which holds the same.
		bool holds_allocator(TypeInfo const* type) {
			type = base(type);
			if (is_variant(type, TypeInfoVariant::ARRAY)) {
				return ArrayType::DYNAMIC == static_cast<TypeInfoArray const*>(type)->array_type;
			}
			return is_variant(type, TypeInfoVariant::STRUCT) && is_text(static_cast<TypeInfoStruct const*>(type)->name, "ResizableArray");
		}

		// Whether a checked node is a function named as a value, like heap_function in Allocator.{heap_function, null}.
		bool names_function(const CheckedNode* node) {
			return node != nullptr && ValueKind::VALUE == node->kind && node->declaration != nullptr
				&& DeclarationKind::FUNCTION == node->declaration->kind && is_variant(node->type, TypeInfoVariant::FUNCTION);
		}

		/*
		 * Every function type a type reaches, through arrays, structs and unions, and its own parameters' and results'; and
		 * with through_pointers, through pointers too, as memory something outside fills in.
		 */
		void open_reached(FunctionValues& values, TypeInfo const* type, bool through_pointers = true) {
			type = base(type);
			if (type == nullptr || (through_pointers && !values.reached.insert(type).second)) {
				return;
			}
			const TypeInfoVariant variant = type->variant;
			if (TypeInfoVariant::FUNCTION == variant) {
				values.open.insert(identity_of(type));
				auto function = static_cast<TypeInfoFunction const*>(type);
				for (const FunctionInput& input : function->input) {
					open_reached(values, input.type);
				}
				for (const FunctionOutput& output : function->output) {
					open_reached(values, output.type);
				}
			}
			else if (TypeInfoVariant::POINTER == variant) {
				if (through_pointers) {
					open_reached(values, static_cast<TypeInfoPointer const*>(type)->base_type);
				}
			}
			else if (TypeInfoVariant::ARRAY == variant) {
				// A view's or a dynamic array's elements are elsewhere, as a pointer's are
				auto array = static_cast<TypeInfoArray const*>(type);
				if (through_pointers || ArrayType::STATIC == array->array_type) {
					open_reached(values, array->element_type, through_pointers);
				}
			}
			else if (TypeInfoVariant::STRUCT == variant) {
				for (const StructMember& member : static_cast<TypeInfoStruct const*>(type)->members) {
					open_reached(values, member.member_type, through_pointers);
				}
			}
			else if (TypeInfoVariant::UNION == variant) {
				for (const UnionVariant& each : static_cast<TypeInfoUnion const*>(type)->variants) {
					for (TypeInfo* held : each.types) {
						open_reached(values, held, through_pointers);
					}
				}
			}
		}

		/*
		 * A function type's value held in place in a value: where, and whether it's the only thing that may be there. A
		 * dynamic array's, its allocator's, which its type doesn't say, has no type and the array's place.
		 */
		struct HeldFunction {
			size_t offset;
			TypeInfo const* type;
			bool certain;
		};

		/*
		 * Every function a type's values hold in place, not through pointers. One in a #union, or in a tagged union with
		 * another variant that has values, isn't certain: something else may be there. An optional's other variant has none.
		 */
		void held_functions(TypeInfo const* type, size_t offset, bool certain, std::vector<HeldFunction>& held) {
			type = base(type);
			if (type == nullptr) {
				return;
			}
			const TypeInfoVariant variant = type->variant;
			if (holds_allocator(type)) {
				held.push_back({ offset, nullptr, certain });
			}
			else if (TypeInfoVariant::FUNCTION == variant) {
				held.push_back({ offset, type, certain });
			}
			else if (TypeInfoVariant::ARRAY == variant) {
				auto array = static_cast<TypeInfoArray const*>(type);
				if (ArrayType::STATIC != array->array_type || array->element_type == nullptr) {
					return;
				}
				std::vector<HeldFunction> element;
				held_functions(array->element_type, 0, certain, element);
				for (size_t i = 0; i < array->count && !element.empty(); ++i) {
					for (const HeldFunction& each : element) {
						held.push_back({ offset + i * array->element_type->size + each.offset, each.type, each.certain });
					}
				}
			}
			else if (TypeInfoVariant::STRUCT == variant) {
				auto structure = static_cast<TypeInfoStruct const*>(type);
				for (const StructMember& member : structure->members) {
					held_functions(member.member_type, offset + member.offset, certain && !structure->is_union, held);
				}
			}
			else if (TypeInfoVariant::UNION == variant) {
				auto tagged = static_cast<TypeInfoUnion const*>(type);
				const bool only = std::ranges::count_if(tagged->variants, [](const UnionVariant& each) { return !each.types.empty(); }) == 1;
				for (const UnionVariant& each : tagged->variants) {
					for (size_t i = 0; i < each.types.size(); ++i) {
						held_functions(each.types[i], offset + (i < each.offsets.size() ? each.offsets[i] : 0), certain && only, held);
					}
				}
			}
		}

		/*
		 * A cast: each function in what it makes comes from outside, unless what it's from has one of that type in the same
		 * place, which was made there. So bit_cast[Visit](found), of a Visit? checked to be one, makes nothing new.
		 */
		void open_cast(FunctionValues& values, TypeInfo const* from, TypeInfo const* made) {
			std::vector<HeldFunction> after;
			held_functions(made, 0, true, after);
			if (after.empty()) {
				return;
			}
			std::vector<HeldFunction> before;
			held_functions(from, 0, true, before);
			auto identity = [](const HeldFunction& each) { return each.type != nullptr ? identity_of(each.type) : std::string(); };
			std::map<size_t, std::string> kept;
			for (const HeldFunction& each : before) {
				if (each.certain) {
					kept[each.offset] = identity(each);
				}
			}
			for (const HeldFunction& each : after) {
				auto iter = kept.find(each.offset);
				if (iter != kept.end() && iter->second == identity(each)) {
					continue;
				}
				if (each.type != nullptr) {
					open_reached(values, each.type);
				}
				else {
					// Opened once every use of an allocator is seen
					values.makes_arrays = true;
				}
			}
		}

		void collect_values(FunctionValues& values, const CheckedBody& checked, ast::Node* node,
			const std::unordered_map<const Declaration*, const StackCheck*>& bodies);

		/*
		 * A call of a function without a checked body: the function types what it gives reaches, and for one that isn't an
		 * intrinsic, what it's given, which it may fill in, may be anything. An intrinsic makes only what it gives in place,
		 * like a bit_cast's value: what a pointer it gives points to, like carrier's block, was stored as its type says.
		 */
		// Whether a type holds a constrained generic's type parameter, through pointers, arrays, structs and functions.
		bool mentions_archetype(TypeInfo const* type, std::unordered_set<TypeInfo const*>& seen) {
			type = base(type);
			if (type == nullptr || !seen.insert(type).second) {
				return false;
			}
			const TypeInfoVariant variant = type->variant;
			if (TypeInfoVariant::ARCHETYPE == variant) {
				return true;
			}
			if (TypeInfoVariant::POINTER == variant) {
				return mentions_archetype(static_cast<TypeInfoPointer const*>(type)->base_type, seen);
			}
			if (TypeInfoVariant::ARRAY == variant) {
				return mentions_archetype(static_cast<TypeInfoArray const*>(type)->element_type, seen);
			}
			if (TypeInfoVariant::STRUCT == variant) {
				for (const StructMember& member : static_cast<TypeInfoStruct const*>(type)->members) {
					if (mentions_archetype(member.member_type, seen)) {
						return true;
					}
				}
			}
			else if (TypeInfoVariant::FUNCTION == variant) {
				auto function = static_cast<TypeInfoFunction const*>(type);
				for (const FunctionInput& input : function->input) {
					if (mentions_archetype(input.type, seen)) {
						return true;
					}
				}
				for (const FunctionOutput& output : function->output) {
					if (mentions_archetype(output.type, seen)) {
						return true;
					}
				}
			}
			return false;
		}

		/*
		 * Whether a function is an instance of a generic for a constrained generic's own type parameters, like
		 * free_array[K] called in map_free's body as it's checked before any instance (docs/types.md, Checked Bodies):
		 * it never runs, only instances for real types do, each with a body of its own.
		 */
		bool instance_over_archetypes(const Declaration* declaration) {
			if (declaration == nullptr || declaration->generic == nullptr) {
				return false;
			}
			std::unordered_set<TypeInfo const*> seen;
			for (TypeInfo const* argument : declaration->generic_arguments) {
				if (mentions_archetype(argument, seen)) {
					return true;
				}
			}
			return false;
		}

		void collect_values_call(FunctionValues& values, const CheckedBody& checked, const ast::Node* node,
			const std::unordered_map<const Declaration*, const StackCheck*>& bodies) {

			if (ast::NodeType::PAREN_GROUP != node->node_type) {
				return;
			}
			auto iter = checked.nodes.find(node);
			const CheckedNode* call = iter == checked.nodes.end() ? nullptr : &iter->second;
			const Declaration* called = call != nullptr ? call->called_declaration : nullptr;
			if (called == nullptr || call->called == nullptr || bodies.contains(called) || instance_over_archetypes(called)) {
				return;
			}
			// One that writes nothing stores no function through what it's given; what it gives is still from outside
			const bool given_too = !called->writes_nothing;
			const bool intrinsic = is_intrinsic(called);
			for (const FunctionOutput& output : call->called->output) {
				open_reached(values, output.type, !intrinsic);
			}
			if (!intrinsic && given_too) {
				for (const FunctionInput& input : call->called->input) {
					open_reached(values, input.type);
				}
			}
		}

		// A package's constant or variable, by its checked value: what that names.
		void collect_declaration(FunctionValues& values, const Declaration* declaration,
			const std::unordered_map<const Declaration*, const StackCheck*>& bodies) {

			if (declaration == nullptr || DeclarationKind::VALUE != declaration->kind || declaration->checked == nullptr
				|| declaration->node == nullptr || !values.seen.insert(declaration).second) {
				return;
			}
			if (ast::Node* value = definition_value(declaration->node)) {
				collect_values(values, *declaration->checked, value, bodies);
			}
		}

		// A struct's fields' defaults, which a literal or a variable that doesn't give them has: what they name.
		void collect_defaults(FunctionValues& values, TypeInfo const* type,
			const std::unordered_map<const Declaration*, const StackCheck*>& bodies) {

			type = base(type);
			if (type == nullptr || !values.types_seen.insert(type).second) {
				return;
			}
			const TypeInfoVariant variant = type->variant;
			if (TypeInfoVariant::POINTER == variant) {
				collect_defaults(values, static_cast<TypeInfoPointer const*>(type)->base_type, bodies);
			}
			else if (TypeInfoVariant::ARRAY == variant) {
				collect_defaults(values, static_cast<TypeInfoArray const*>(type)->element_type, bodies);
			}
			else if (TypeInfoVariant::UNION == variant) {
				for (const UnionVariant& each : static_cast<TypeInfoUnion const*>(type)->variants) {
					for (TypeInfo* held : each.types) {
						collect_defaults(values, held, bodies);
					}
				}
			}
			else if (TypeInfoVariant::STRUCT == variant) {
				for (const StructMember& member : static_cast<TypeInfoStruct const*>(type)->members) {
					collect_defaults(values, member.member_type, bodies);
					if (!member.has_value) {
						continue;
					}
					const Declaration* named = member.default_declaration;
					if (StructMember::Default::DECLARATION == member.default_kind && named != nullptr) {
						if (DeclarationKind::FUNCTION == named->kind && is_variant(named->value_type, TypeInfoVariant::FUNCTION)) {
							values.named[identity_of(named->value_type)].insert(named);
						}
						collect_declaration(values, named, bodies);
					}
					if (StructMember::Default::EXPRESSION == member.default_kind && member.default_checked != nullptr
						&& member.default_expression != nullptr && values.seen.insert(member.default_checked.get()).second) {
						collect_values(values, *member.default_checked, member.default_expression, bodies);
					}
				}
			}
		}

		void collect_values(FunctionValues& values, const CheckedBody& checked, ast::Node* node,
			const std::unordered_map<const Declaration*, const StackCheck*>& bodies) {

			if (ast::NodeType::FUNCTION == node->node_type) {
				// A function declared inside, collected from its own checked body
				return;
			}
			auto found_of = [&](const auto& map, const ast::Node* key) -> const CheckedNode* {
				auto iter = map.find(key);
				return iter == map.end() ? nullptr : &iter->second;
			};
			// A function named, a constant it may name, and the type, whose fields' defaults it may have
			auto note = [&](const CheckedNode* found, bool called) {
				if (found == nullptr) {
					return;
				}
				if (!called && names_function(found)) {
					values.named[identity_of(found->type)].insert(found->declaration);
				}
				collect_declaration(values, found->declaration, bodies);
				collect_defaults(values, found->type, bodies);
				TypeInfo const* type = base(found->type);
				if (is_variant(type, TypeInfoVariant::STRUCT) && is_text(static_cast<TypeInfoStruct const*>(type)->name, "Allocator")) {
					values.allocators.insert(type);
				}
			};
			const CheckedNode* head = found_of(checked.heads, node);
			if (ast::NodeType::IDENTIFIER == node->node_type && head != nullptr && !node->children.empty()) {
				// A chain: each value in it, a function among them unless the next step calls it
				const CheckedNode* previous = head;
				for (size_t i = head->next; i < node->children.size(); ++i) {
					ast::Node* child = node->children[i];
					std::vector<ast::Node*> arguments;
					while (i + 1 < node->children.size() && !is_postfix_marker(node->children[i + 1])) {
						arguments.push_back(node->children[++i]);
					}
					const CheckedNode* step = found_of(checked.nodes, child);
					const bool calls_it = ast::NodeType::PAREN_GROUP == child->node_type && step != nullptr && previous != nullptr
						&& step->called_declaration != nullptr && step->called_declaration == previous->declaration;
					note(previous, calls_it);
					ast::Node* where = ast::NodeType::DOT_ACCESS == child->node_type && !arguments.empty() ? arguments[0] : child;
					previous = found_of(checked.nodes, where);
					// What a call or an index is given, expressions of their own; a member's name isn't one
					if (ast::NodeType::DOT_ACCESS != child->node_type) {
						for (ast::Node* argument : arguments) {
							collect_values(values, checked, argument, bodies);
						}
						for (ast::Node* argument : child->children) {
							collect_values(values, checked, argument, bodies);
						}
					}
					collect_values_call(values, checked, child, bodies);
				}
				note(previous, false);
				return;
			}
			else if (ast::NodeType::CAST == node->node_type) {
				// A cast to a type that holds a function, from one that doesn't hold it there, makes a value of it from outside
				const bool automatic = TokenType::KEYWORD_AUTO_CAST == node->value.type || TokenType::SYM_LPAREN == node->value.type;
				const size_t value_index = automatic ? 0 : 1;
				const CheckedNode* target = head != nullptr ? head : found_of(checked.nodes, node);
				const CheckedNode* from = node->children.size() > value_index ? found_of(checked.nodes, node->children[value_index]) : nullptr;
				// null has none
				if (target != nullptr && (from == nullptr || ValueKind::NULL_VALUE != from->kind)) {
					open_cast(values, from != nullptr ? from->type : nullptr, target->type);
				}
				note(head, false);
				note(found_of(checked.nodes, node), false);
			}
			else {
				note(head, false);
				note(found_of(checked.nodes, node), false);
			}
			collect_values_call(values, checked, node, bodies);
			for (ast::Node* child : node->children) {
				collect_values(values, checked, child, bodies);
			}
		}
	}

	bool check_pending_bounds(const std::vector<StackCheck>& functions) {
		/*
		 * What each function may write (docs/types.md, What a Call Keeps): what its body stores outside its own locals,
		 * and what each function it calls may write, worked out together until nothing more is added, so functions that
		 * call each other share what they write. A call through a value calls each function that may be one of its type
		 * (FunctionValues), or anything when one may come from outside; a call to one without a checked body, like a
		 * foreign function, may write anything; an intrinsic what its signature lets it (call_effects). One whose body
		 * has errors is taken to write nothing (Summaries::failed).
		 */
		Summaries summaries;
		// Those with bodies, errors in them or not: what isn't among them is from outside what's checked
		std::unordered_map<const Declaration*, const StackCheck*> inside;
		for (const StackCheck& function : functions) {
			if (function.declaration == nullptr) {
				continue;
			}
			if (!function.failed && function.checked != nullptr) {
				summaries.bodies[function.declaration] = &function;
			}
			else {
				summaries.failed.insert(function.declaration);
			}
			inside[function.declaration] = &function;
		}
		// Which functions a call through a value of each type may go to (FunctionValues)
		FunctionValues values;
		for (const StackCheck& function : functions) {
			if (!function.failed && function.checked != nullptr) {
				collect_values(values, *function.checked, function.body, inside);
			}
		}
		if (values.makes_arrays) {
			for (TypeInfo const* allocator : values.allocators) {
				open_reached(values, allocator);
			}
		}
		// Functions that give back a pointer they're given, which a local defined as a call to one is (find_pointers)
		std::unordered_map<const Declaration*, size_t> passes;
		for (const auto& [declaration, function] : summaries.bodies) {
			if (std::optional<size_t> parameter = passed_through(*function)) {
				passes[declaration] = *parameter;
			}
		}
		std::unordered_map<const Declaration*, Writes> scanned;
		KnownEffects effects;
		for (const StackCheck& function : functions) {
			if (function.declaration == nullptr) {
				continue;
			}
			// Trusted to write nothing the program holds values in, over what its body writes; or taken to
			if (function.declaration->writes_nothing || summaries.failed.contains(function.declaration)) {
				effects.functions[function.declaration] = CallWrites{};
				continue;
			}
			Writes writes;
			// The pointers it was given, which what it writes through in place is kept apart for (CallWrites)
			std::unordered_set<const void*> rebound;
			find_rebound(*function.checked, function.body, rebound);
			const std::vector<const void*>& parameters = function.checked->parameters;
			for (size_t k = 0; k < parameters.size() && k < function.type->input.size(); ++k) {
				if (parameters[k] != nullptr && !rebound.contains(parameters[k])
					&& is_variant(function.type->input[k].type, TypeInfoVariant::POINTER)) {
					writes.pointers[parameters[k]] = k;
				}
			}
			find_pointers(*function.checked, function.body, rebound, passes, writes);
			scan_writes(*function.checked, function.body, writes);
			// A call through a value: a call to each function that may be one of its type, or anything when that's open
			for (const std::string& type : writes.through_values) {
				auto named = values.named.find(type);
				if (values.open.contains(type) || named == values.named.end()) {
					writes.direct.add_other(writes_everything());
					continue;
				}
				for (const Declaration* each : named->second) {
					writes.calls.push_back(CallSite{ each, {} });
				}
			}
			effects.functions[function.declaration] = writes.direct;
			scanned[function.declaration] = std::move(writes);
		}
		/*
		 * What a call writes through a pointer parameter is the caller's through its own, when what it gives is one, in
		 * place, with the paths joined; by type otherwise
		 */
		bool changed = true;
		while (changed) {
			changed = false;
			for (const auto& [declaration, writes] : scanned) {
				CallWrites& own = effects.functions.at(declaration);
				for (const CallSite& site : writes.calls) {
					if (own.writes_anything()) {
						break;
					}
					auto known = effects.functions.find(site.called);
					if (known == effects.functions.end()) {
						changed = own.add_other(writes_everything()) || changed;
						continue;
					}
					// A copy when it's this one, which adding to changes
					const CallWrites copy = site.called == declaration ? known->second : CallWrites{};
					const CallWrites& callee = site.called == declaration ? copy : known->second;
					changed = own.add_other(callee.other) || changed;
					for (const ParamWrite& write : callee.through) {
						const std::optional<Rooted>& given = write.parameter < site.given.size() ? site.given[write.parameter] : std::nullopt;
						if (given.has_value()) {
							const std::optional<std::string> term = write.term.has_value()
								? std::optional<std::string>(given->path + *write.term) : std::nullopt;
							changed = own.add_through(given->parameter, given->path + write.path, term, write.effects) || changed;
						}
						else {
							changed = own.add_other(write.effects) || changed;
						}
					}
				}
			}
		}
		// And what a call through a value of each type may write, which a body's proof forgets at one
		for (const auto& [type, named] : values.named) {
			Effects& through = effects.values[type];
			if (values.open.contains(type)) {
				through = writes_everything();
				continue;
			}
			for (const Declaration* each : named) {
				auto known = effects.functions.find(each);
				through.merge(known != effects.functions.end() ? known->second.all : writes_everything());
				if (through.everything) {
					break;
				}
			}
		}
		summaries.effects = &effects;
		SharedResults shared;
		summaries.shared = &shared;
		std::vector<const StackCheck*> pending;
		for (const StackCheck& function : functions) {
			if (function.bounds_pending && !function.failed && function.checked != nullptr) {
				pending.push_back(&function);
			}
		}
		/*
		 * Each proven again by whichever thread takes it next: this one, and with more than one pending, helpers, up to
		 * about one a physical core. Each has summaries of its own, for the calls it's working out, and shares what's
		 * worked out (SharedResults)
		 */
		std::atomic<size_t> next = 0;
		std::atomic<bool> clean = true;
		auto work = [&](Summaries own) {
			for (size_t k = next++; k < pending.size(); k = next++) {
				if (!own.failed.empty()) {
					// Not reported if it may only fail for what a body with errors would have said
					own.guessed = false;
					if (prove(*pending[k], &own, false, nullptr)) {
						continue;
					}
					if (own.guessed) {
						clean = false;
						continue;
					}
				}
				if (!prove(*pending[k], &own, true, nullptr)) {
					clean = false;
				}
			}
		};
		const size_t threads = std::min<size_t>(pending.size(), std::max(1u, std::thread::hardware_concurrency() / 2));
		std::vector<std::jthread> helpers;
		for (size_t t = 1; t < threads; ++t) {
			helpers.emplace_back(work, summaries);
		}
		work(summaries);
		helpers.clear();
		return clean;
	}

}
