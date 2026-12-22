#pragma once

#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "front_end/checking.h"
#include "front_end/info.h"

namespace hemera {

	/*
	 * Bounds proofs (docs/types.md, Bounds Checking): every index into an array or string, and every
	 * slice's bounds, must be proven in bounds at compile time, from constants, conditions that lead
	 * to it, and loops over a range or the elements.
	 */

	/// <summary>
	/// Checks a function's checked body, reporting each index or slice it can't prove in bounds, unless reporting is
	/// false, when they're only counted. A call to another function forgets everything known through pointers, as what
	/// each may write isn't known until every body is checked (check_pending_bounds). When nonzero_divisors is given, each
	/// integer division whose divisor is proven at least 1 is added to it (CheckedBody::nonzero_divisors). When wanted is
	/// given, each integer constant the body names whose value has to be computed, and isn't in checked's
	/// computed_constants, is added to it, once. Returns whether every index was proven.
	/// </summary>
	bool check_bounds(const CheckedBody& checked, ast::Node* body, TypeInfoFunction const* type, const std::string& file_path,
		bool reporting = true, std::unordered_map<const ast::Node*, bool>* nonzero_divisors = nullptr,
		std::vector<Declaration*>* wanted = nullptr);

	/// <summary>
	/// Once every body is checked: works out what each function may write, by type (docs/types.md, What a Call Keeps),
	/// its calls' included, then proves again, reporting, each function whose indexes weren't all proven without it
	/// (StackCheck::bounds_pending), a call forgetting only what it may have changed. Those are proven on this thread and
	/// up to about one more a physical core, which it waits for; functions must not change meanwhile. Returns whether every
	/// one was.
	/// </summary>
	bool check_pending_bounds(const std::vector<StackCheck>& functions);

}
