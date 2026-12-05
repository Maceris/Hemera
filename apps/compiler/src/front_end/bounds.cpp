#include <algorithm>
#include <cstdlib>
#include <format>
#include <functional>
#include <limits>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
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
 * A loop's head keeps what holds every time around: starting from everything known before it, it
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

		bool disjoint_paths(std::string_view a, std::string_view b) {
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

		// What's known: a - b <= c for each (a, b). Unreachable code knows everything.
		struct Facts {
			bool reachable = true;
			std::map<std::pair<Term, Term>, int64_t> bounds;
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
		 * What a function's integer result is proven to be at every return, once every body is checked: at most a
		 * constant, and at most an array parameter's count, by the parameter's place
		 */
		struct ResultBound {
			bool known = false;
			std::optional<int64_t> most;
			std::optional<size_t> parameter;
		};

		struct Summaries;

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
			// How many such reads there have been, which numbers each one's term
			size_t unknown_reads = 0;
			/*
			 * The constants the body compares against, a step either side, and their negations: where a loop's bound
			 * that keeps loosening is tried before it's dropped (widen), like a counter kept below a fixed array's count
			 */
			std::set<int64_t> thresholds = {};
			// The functions that write no memory but their own locals, which a call to keeps what's known; null for none
			const std::unordered_set<const Declaration*>* writes_nothing = nullptr;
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
			std::vector<bool> return_within = {};
			/*
			 * Each parameter's value on entry, an integer's or an array's count, as a term of its own that reassigning the
			 * parameter doesn't change, which a return's compared with; none for another kind
			 */
			std::vector<std::optional<Term>> entries = {};
			/*
			 * Where to record what's proven of each integer division's divisor (note_divisor), by its operator's node:
			 * 0 for not proven nonzero, 1 for at least 1, 2 for at least 1 and at most what its type holds; null for
			 * nothing recorded
			 */
			std::unordered_map<const ast::Node*, int>* divisors = nullptr;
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
			return bounded_by_type(analysis, term_for(analysis, TermKind::LOCAL, local, "", is_unsigned(type)), type);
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
			Facts result;
			for (size_t i = 0; i < left.terms.size(); ++i) {
				for (size_t j = 0; j < left.terms.size(); ++j) {
					if (i == j) {
						continue;
					}
					const Term from = left.terms[i];
					const Term to = left.terms[j];
					auto from_right = right.index.find(from);
					auto to_right = right.index.find(to);
					if (from_right == right.index.end() || to_right == right.index.end()) {
						continue;
					}
					const int64_t a = left.distance[i][j];
					const int64_t b = right.distance[from_right->second][to_right->second];
					// to - from <= the looser
					if (a < UNBOUNDED && b < UNBOUNDED) {
						add(result, to, from, std::max(a, b));
					}
				}
			}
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

		// Something wrote memory, or called a function that may have.
		void forget_memory(Analysis& analysis, Facts& facts) {
			forget(analysis, facts, [&](Term term) {
				const TermInfo& info = analysis.terms[term];
				return info.through_pointer || (info.local != nullptr && analysis.address_taken.contains(info.local));
			});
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
		};

		Value evaluate(Analysis& analysis, Facts& facts, ast::Node* node);
		void walk_statement(Analysis& analysis, Facts& facts, ast::Node* statement);
		void walk_block(Analysis& analysis, Facts& facts, ast::Node* block);
		std::pair<Facts, Facts> condition(Analysis& analysis, const Facts& facts, ast::Node* node);
		void note_divisor(Analysis& analysis, const Facts& facts, const ast::Node* where, const Value& divisor, TypeInfo const* type);
		void call_result(Analysis& analysis, const Facts& facts, const CheckedNode* found, const ast::Node* paren,
			const std::vector<ast::Node*>& arguments, bool writes_nothing, Value& result);

		// The term for a path from a chain's local, remembering the locals its indexes are.
		Term path_term(Analysis& analysis, const Chain& chain, const std::string& path, bool nonnegative) {
			const Term term = term_for(analysis, TermKind::PATH, chain.local, path, nonnegative);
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
			if (chain.path.empty()) {
				return of_term(term_for(analysis, TermKind::COUNT, chain.local, "", true));
			}
			return of_term(path_term(analysis, chain, chain.path, true));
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

		void check_index(Analysis& analysis, const Facts& facts, const Chain& collection, ast::Node* index, const Value& value) {
			const Value count = count_of(analysis, collection);
			// What's known of a sum, like at + i, as itself, if what's known of its terms doesn't do
			const auto fits = [&](const Value& each) {
				return at_least_zero(analysis, facts, each) && below(analysis, facts, each, count, -1);
			};
			if (!fits(value) && !(value.sum.has_value() && fits(as_sum(value)))) {
				report(analysis, index, "this index isn't proven to be in bounds: check it against the count first, "
					"or loop over the elements (docs/types.md, Bounds Checking)");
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
					"and its end at most the count (docs/types.md, Bounds Checking)");
			}
			if (high.known && low.known && ZERO == low.term && 0 == high.spread) {
				Value sliced = high;
				sliced.offset -= low.offset;
				return sliced;
			}
			return std::nullopt;
		}

		Chain evaluate_name(Analysis& analysis, ast::Node* node, const CheckedNode* found) {
			Chain chain;
			if (found == nullptr || ValueKind::POISONED == found->kind) {
				chain.pathless = true;
				return chain;
			}
			chain.kind = found->kind;
			chain.type = found->type;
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
			if (auto value = constant_value(&analysis.checked, node, 0)) {
				chain.value = constant(*value);
			}
			// A constant string's count is its literal's length
			Declaration* declaration = found->declaration;
			if (declaration != nullptr && DeclarationKind::VALUE == declaration->kind && declaration->node != nullptr
				&& is_variant(found->type, TypeInfoVariant::STRING)) {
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
			return of_term(result);
		}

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
						next = evaluate_name(analysis, arguments[0], found);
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
						if (member == "count" && is_indexable(current.type)) {
							next.value = count_of(analysis, current);
						}
						// An integer field reached from a local, like text.count: a path of its own
						else if (is_variant(found->type, TypeInfoVariant::INTEGER) && next.local != nullptr && !next.pathless) {
							next.value = of_term(bounded_by_type(analysis, path_term(analysis, next, next.path + "#", is_unsigned(found->type)),
								found->type));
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
					/*
					 * What the call may have written; runtime.assert writes nothing when it returns, nor does a function
					 * found to write no memory but its own locals (check_pending_bounds)
					 */
					const bool writes_nothing = analysis.writes_nothing != nullptr && found->called_declaration != nullptr
						&& analysis.writes_nothing->contains(found->called_declaration);
					if (ValueKind::BUILTIN_FUNCTION != current.kind && !asserts && !writes_nothing) {
						forget_memory(analysis, facts);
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
						call_result(analysis, facts, found, child, arguments, writes_nothing, next.value);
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
					// An integer pointed to, like most^, is a path of its own, as a field reached from a local is
					if (is_variant(found->type, TypeInfoVariant::INTEGER) && next.local != nullptr && !next.pathless) {
						next.value = of_term(bounded_by_type(analysis, path_term(analysis, next, next.path + "#", is_unsigned(found->type)),
							found->type));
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
				Chain chain = evaluate_name(analysis, node, head != nullptr ? head : whole);
				if (ValueKind::BUILTIN_FUNCTION == chain.kind && is_text(node->value.value, "todo")) {
					chain.never_returns = true;
				}
				return chain;
			}
			ast::Node* name = head->next > 0 ? node->children[head->next - 1] : node;
			Chain current = evaluate_name(analysis, name, head);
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
				&& (TokenType::OPERATOR_DIVIDE == op || TokenType::OPERATOR_RIGHT_SHIFT_LOGICAL == op)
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
				result.nonnegative = true;
			}
			// A bounded value divided by a positive constant, or shifted right
			if ((TokenType::OPERATOR_DIVIDE == op || TokenType::OPERATOR_RIGHT_SHIFT_LOGICAL == op) && !left.known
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
					forget_memory(analysis, facts);
					return Value{};
				}
				if (TokenType::KEYWORD_OR_ELSE == op || TokenType::KEYWORD_OR_RETURN == op) {
					evaluate(analysis, facts, node->children[0]);
					Facts otherwise = facts;
					evaluate(analysis, otherwise, node->children[1]);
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
		 * A return, while working out the function's result's bound: the most every return so far gives, and whether each
		 * is at most each array parameter's count, as its local's count term, which a caller knows of what it passes
		 */
		void record_return(Analysis& analysis, const Facts& facts, const Value& value) {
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

		Chain evaluate_chain(Analysis& analysis, Facts& facts, ast::Node* node);

		/*
		 * A call's integer result, from what the function's returns are proven to be (result_of): at most a constant, and
		 * at most the count of what it's given for an array parameter, when that's a constant, a local's count, or
		 * anything the call can't have changed, as it writes nothing.
		 */
		void call_result(Analysis& analysis, const Facts& facts, const CheckedNode* found, const ast::Node* paren,
			const std::vector<ast::Node*>& arguments, bool writes_nothing, Value& result) {

			const ResultBound bound = result_of(*analysis.summaries, found->called_declaration);
			if (!bound.known) {
				return;
			}
			if (bound.most.has_value()) {
				result.at_most = result.at_most.has_value() ? std::min(*result.at_most, *bound.most) : *bound.most;
			}
			if (bound.parameter.has_value()) {
				// The argument given for it: by where the checker put each, or in order when none's named
				std::optional<size_t> given;
				auto split = analysis.checked.argument_parameters.find(paren);
				if (split != analysis.checked.argument_parameters.end()) {
					for (size_t j = 0; j < split->second.size(); ++j) {
						if (split->second[j] == *bound.parameter) {
							given = j;
						}
					}
				}
				else if (*bound.parameter < arguments.size()) {
					bool named = false;
					for (const ast::Node* argument : arguments) {
						named = named || (ast::NodeType::BINARY_OPERATOR == argument->node_type && is_assign(argument));
					}
					if (!named) {
						given = *bound.parameter;
					}
				}
				if (given.has_value() && *given < arguments.size()) {
					Facts reading = facts;
					const CheckedNode* argument = found_at(analysis, arguments[*given]);
					const bool integer = argument != nullptr && is_variant(argument->type, TypeInfoVariant::INTEGER);
					const Value count = integer ? evaluate(analysis, reading, arguments[*given])
						: count_of(analysis, evaluate_chain(analysis, reading, arguments[*given]));
					if (count.known && 0 == count.spread) {
						// What the call can't have changed: a constant, a local's count or value, or anything, if it writes nothing
						const TermKind kind = analysis.terms[count.term].kind;
						const bool kept = ZERO == count.term || writes_nothing || TermKind::COUNT == kind
							|| (TermKind::LOCAL == kind && !analysis.terms[count.term].through_pointer
								&& (analysis.terms[count.term].local == nullptr
									|| !analysis.address_taken.contains(analysis.terms[count.term].local)));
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
			result.nonnegative = result.nonnegative || is_unsigned(found->type);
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
		std::pair<Facts, Facts> condition(Analysis& analysis, const Facts& facts, ast::Node* node) {
			if (ast::NodeType::PAREN_GROUP == node->node_type && node->children.size() == 1) {
				return condition(analysis, facts, node->children[0]);
			}
			if (ast::NodeType::UNARY_OPERATOR == node->node_type && TokenType::OPERATOR_NOT == node->value.type && !node->children.empty()) {
				auto [when_true, when_false] = condition(analysis, facts, node->children[0]);
				return { when_false, when_true };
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

		// ---------------------------------------------------------------------------------------------
		// Statements

		// The locals a statement assigns anywhere in it, and whether it writes memory or calls.
		// What a loop's body may change.
		struct Changes {
			std::unordered_set<const void*> locals;
			bool writes_memory = false;
		};

		// The locals a statement assigns anywhere in it, and whether it writes memory or calls.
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
						changed.writes_memory = true;
					}
				}
			}
			// A call, which the checker recorded with what it calls
			if (ast::NodeType::PAREN_GROUP == node->node_type) {
				const CheckedNode* found = found_at(analysis, node);
				if (found != nullptr && found->called != nullptr) {
					changed.writes_memory = true;
				}
			}
			for (ast::Node* child : node->children) {
				assigned_in(analysis, child, changed);
			}
		}

		bool changes(const Analysis& analysis, const Changes& changed, Term term) {
			const TermInfo& info = analysis.terms[term];
			if (ZERO == term) {
				return false;
			}
			return changed.locals.contains(info.local)
				|| (changed.writes_memory && (info.through_pointer || analysis.address_taken.contains(info.local)));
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
						result.bounds[pair] = again;
					}
					else if (auto threshold = analysis.thresholds.lower_bound(again); threshold != analysis.thresholds.end()) {
						result.bounds[pair] = *threshold;
					}
				}
			}
			return result;
		}

		/*
		 * Walks a loop: around(head, breaks) goes around once from what's known at its head, and gives
		 * what's known coming back to it. First, quietly, what holds every time around; then once more,
		 * reporting, from that. Gives that head, with breaks set from the last time around.
		 */
		Facts walk_around(Analysis& analysis, const Facts& before,
			const std::function<Facts(const Facts& head, std::vector<Facts>& breaks)>& around, std::vector<Facts>& breaks) {

			// Everything the facts before imply, written out, so what still holds can be kept: in terms of
			// everything the loop mentions, which going around once quietly makes terms for
			Facts head = before;
			if (head.reachable) {
				std::vector<Facts> ignored;
				++analysis.quiet;
				around(before, ignored);
				--analysis.quiet;
				std::vector<Term> every;
				for (Term term = 1; term < analysis.terms.size(); ++term) {
					every.push_back(term);
				}
				const Closure closure = close(analysis, before, every);
				if (!closure.contradiction) {
					for (size_t i = 0; i < closure.terms.size(); ++i) {
						for (size_t j = 0; j < closure.terms.size(); ++j) {
							if (i != j && closure.distance[i][j] < UNBOUNDED) {
								add(head, closure.terms[j], closure.terms[i], closure.distance[i][j]);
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
			else if (names.size() == 1) {
				// A variable without a value starts at zero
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
			else if (is_indexable(found->type) && !static_count(found->type).has_value() && value_node != nullptr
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
					auto changed = [&](Term term) {
						if (moved && term == stored) {
							return false;
						}
						const TermInfo& info = analysis.terms[term];
						/*
						 * Another field of what the same local reaches, whose bytes the store's can't be, its index
						 * proven, like holder.count across holder.name[i] = byte
						 */
						const bool pathed = chain.local != nullptr && !chain.pathless;
						const void* store_local = pathed ? chain.local : chain.within_local;
						const std::string& store_path = pathed ? chain.path : chain.within;
						if (TermKind::PATH == info.kind && term != stored && store_local != nullptr && !store_path.empty()
							&& info.local == store_local && disjoint_paths(info.path, store_path)) {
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
						return (found != nullptr && found->local != nullptr && TermKind::PATH == info.kind && info.local == found->local)
							|| info.through_pointer || (info.local != nullptr && analysis.address_taken.contains(info.local));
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
			Facts after = walk_around(analysis, before, around, breaks);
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
			walk_around(analysis, facts, around, breaks);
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
				std::optional<Value> first;
				for (ast::Node* child : statement->children) {
					if (ast::NodeType::LIST == child->node_type) {
						for (ast::Node* each : child->children) {
							const Value value = evaluate(analysis, facts, each);
							if (!first.has_value()) {
								first = value;
							}
						}
					}
					else {
						const Value value = evaluate(analysis, facts, child);
						if (!first.has_value()) {
							first = value;
						}
					}
				}
				if (analysis.collecting && facts.reachable) {
					record_return(analysis, facts, first.value_or(Value{}));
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

		void walk_block(Analysis& analysis, Facts& facts, ast::Node* block) {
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
						walk_block(analysis, facts, chain[chosen->variant]->children.back());
					}
					continue;
				}
				walk_statement(analysis, facts, statement);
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
		const std::unordered_set<const Declaration*>* writes_nothing, bool reporting,
		std::unordered_map<const ast::Node*, bool>* nonzero_divisors) {

		Analysis analysis{ checked, type, file_path, { TermInfo{} }, {}, {}, {}, 0, {}, 0, {}, {} };
		analysis.writes_nothing = writes_nothing;
		analysis.silent = !reporting;
		std::unordered_map<const ast::Node*, int> divisors;
		analysis.divisors = nonzero_divisors != nullptr ? &divisors : nullptr;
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
		 * What's known of other functions once every body is checked (check_pending_bounds): which write nothing, and what
		 * each's integer result is proven to be, worked out from its body when a call to it is first met, and kept
		 */
		struct Summaries {
			const std::unordered_set<const Declaration*>* writes_nothing = nullptr;
			std::unordered_map<const Declaration*, const StackCheck*> bodies;
			std::unordered_map<const Declaration*, ResultBound> results;
			/*
			 * Those being worked out, innermost last; and those found on a loop of calls, which know nothing of each
			 * other's results, so what's known doesn't depend on which was met first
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
			analysis.writes_nothing = summaries != nullptr ? summaries->writes_nothing : nullptr;
			analysis.summaries = summaries;
			analysis.silent = !reporting;
			Facts facts;
			if (result != nullptr) {
				analysis.collecting = true;
				const std::vector<const void*>& parameters = function.checked->parameters;
				analysis.return_within.assign(parameters.size(), true);
				analysis.entries.assign(parameters.size(), std::nullopt);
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
				}
			}
			find_address_taken(analysis, function.body);
			find_deferred_writes(analysis, function.body, false);
			walk_block(analysis, facts, function.body);
			if (result != nullptr) {
				result->known = analysis.returns_seen;
				result->most = analysis.return_most;
				for (size_t k = 0; k < analysis.return_within.size(); ++k) {
					if (analysis.return_within[k]) {
						result->parameter = k;
						break;
					}
				}
			}
			return analysis.errors == 0;
		}

		ResultBound result_of(Summaries& summaries, const Declaration* declaration) {
			if (auto known = summaries.results.find(declaration); known != summaries.results.end()) {
				return known->second;
			}
			auto body = summaries.bodies.find(declaration);
			if (body == summaries.bodies.end()) {
				return ResultBound{};
			}
			auto calling = std::find(summaries.working.begin(), summaries.working.end(), declaration);
			if (calling != summaries.working.end()) {
				summaries.on_loop.insert(calling, summaries.working.end());
				return ResultBound{};
			}
			const StackCheck& function = *body->second;
			if (function.type->output.empty() || !is_variant(function.type->output[0].type, TypeInfoVariant::INTEGER)) {
				summaries.results[declaration] = ResultBound{};
				return ResultBound{};
			}
			summaries.working.push_back(declaration);
			ResultBound bound;
			prove(function, &summaries, false, &bound);
			summaries.working.pop_back();
			if (summaries.on_loop.contains(declaration)) {
				bound = ResultBound{};
			}
			summaries.results[declaration] = bound;
			return bound;
		}

		// What a body may write, as check_pending_bounds needs it: whether it stores outside its own locals, and what it calls.
		struct Writes {
			bool stores = false;
			std::vector<const Declaration*> calls;
		};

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

		void scan_writes(const CheckedBody& checked, ast::Node* node, Writes& writes) {
			if (ast::NodeType::FUNCTION == node->node_type) {
				// A function declared inside is one of its own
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
					if (!is_wildcard(target) && !stores_locally(checked, target)) {
						writes.stores = true;
					}
				}
			}
			if (ast::NodeType::PAREN_GROUP == node->node_type) {
				auto iter = checked.nodes.find(node);
				const CheckedNode* found = iter == checked.nodes.end() ? nullptr : &iter->second;
				// A call: of a declared function, or through a value, which may be anything
				if (found != nullptr && found->called != nullptr && !is_runtime_assert(found)) {
					if (found->called_declaration != nullptr) {
						writes.calls.push_back(found->called_declaration);
					}
					else {
						writes.stores = true;
					}
				}
			}
			for (ast::Node* child : node->children) {
				scan_writes(checked, child, writes);
			}
		}

	}

	bool check_pending_bounds(const std::vector<StackCheck>& functions) {
		/*
		 * Which functions write no memory but their own locals: each whose body stores nowhere else, and calls only
		 * functions that don't either. All are taken to, then those that store or call what may are taken out until
		 * nothing changes, so functions that call each other and store nowhere stay. One without a checked body, a
		 * foreign function, an intrinsic or a call through a value, may write anything.
		 */
		std::unordered_map<const Declaration*, Writes> scanned;
		std::unordered_set<const Declaration*> writes_nothing;
		for (const StackCheck& function : functions) {
			if (function.failed || function.checked == nullptr || function.declaration == nullptr) {
				continue;
			}
			Writes writes;
			scan_writes(*function.checked, function.body, writes);
			scanned[function.declaration] = std::move(writes);
			writes_nothing.insert(function.declaration);
		}
		bool changed = true;
		while (changed) {
			changed = false;
			for (const auto& [declaration, writes] : scanned) {
				if (!writes_nothing.contains(declaration)) {
					continue;
				}
				bool writes_somewhere = writes.stores;
				for (const Declaration* called : writes.calls) {
					writes_somewhere = writes_somewhere || !writes_nothing.contains(called);
				}
				if (writes_somewhere) {
					writes_nothing.erase(declaration);
					changed = true;
				}
			}
		}
		Summaries summaries;
		summaries.writes_nothing = &writes_nothing;
		for (const StackCheck& function : functions) {
			if (!function.failed && function.checked != nullptr && function.declaration != nullptr) {
				summaries.bodies[function.declaration] = &function;
			}
		}
		bool clean = true;
		for (const StackCheck& function : functions) {
			if (function.bounds_pending && !function.failed && function.checked != nullptr) {
				clean = prove(function, &summaries, true, nullptr) && clean;
			}
		}
		return clean;
	}

}
