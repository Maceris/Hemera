#include <chrono>
#include <filesystem>
#include <format>
#include <fstream>
#include <regex>
#include <set>
#include <string>
#include <vector>

#include "gtest/gtest.h"

#include "hemera_errors.h"
#include "cmd_line/options.h"
#include "error/reporting.h"
#include "front_end/front_end.h"
#include "front_end/info.h"
#include "front_end/name_index.h"
#include "front_end/names.h"
#include "hmir/hmir_dialect.h"
#include "lexer/lexer.h"
#include "parser/parser.h"
#include "../string_cache_guard.h"

#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/IR/BuiltinDialect.h"
#include "mlir/IR/Verifier.h"

using hemera::Allocator;
using hemera::MyVector;
using hemera::Token;

// The reported errors' codes, like "E4002 E4005", for failure messages.
static std::string codes(const std::vector<hemera::ErrorCode>& errors) {
	std::string result;
	for (hemera::ErrorCode code : errors) {
		result += hemera::error_info_map->find(code)->second.string_value;
		result += " ";
	}
	return result;
}

// The reported errors' codes and their messages, one to a line, for failure messages that say what went wrong.
static std::string reported(const std::vector<hemera::ErrorCode>& errors) {
	std::string result = codes(errors);
	for (const std::string& message : *hemera::error_messages()) {
		result += "\n" + message;
	}
	return result;
}

static std::filesystem::path scenario(std::string_view name) {
	return std::filesystem::path(__FILE__).remove_filename() / "scenarios" / name;
}

/*
 * An MLIR context, builder and module with the dialects the front end emits,
 * and the ProgramInfo built on them.
 */
struct FrontEndFixture {
	mlir::MLIRContext context;
	mlir::OpBuilder builder;
	mlir::ModuleOp module;
	hemera::ProgramInfo* program_info;

	FrontEndFixture()
		: context{}
		, builder{ &context }
		, module{}
		, program_info{ nullptr }
	{
		context.loadDialect<mlir::BuiltinDialect>();
		context.loadDialect<mlir::func::FuncDialect>();
		context.loadDialect<hmir::HemeraDialect>();
		module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "test");
		program_info = new hemera::ProgramInfo(&context, &builder, &module);
	}

	~FrontEndFixture() {
		delete program_info;
		module.erase();
	}

	FrontEndFixture(const FrontEndFixture&) = delete;
	FrontEndFixture(FrontEndFixture&&) = delete;
	FrontEndFixture& operator=(const FrontEndFixture&) = delete;
	FrontEndFixture& operator=(FrontEndFixture&&) = delete;
};

/*
 * Runs the front end on a package, with std at std_path if given.
 * Returns the errors it reported.
 */
static std::vector<hemera::ErrorCode> process_package(FrontEndFixture& fixture,
	const std::filesystem::path& package, const std::filesystem::path& std_path = {},
	const std::vector<std::string>& allowed_warnings = {}, const std::vector<std::string>& denied_warnings = {}) {

	hemera::reset_reporting_storage();

	hemera::Options options;
	options.input = std::filesystem::canonical(package);
	if (!std_path.empty()) {
		options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_path);
	}
	options.allowed_warnings = allowed_warnings;
	options.denied_warnings = denied_warnings;

	hemera::kick_off_processing(fixture.program_info, &options);

	return *hemera::error_list();
}

TEST(FrontEnd, FollowsImports)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture,
		scenario("imports/main"), scenario("imports/fake_std"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	// main, neighbor, fake_io and deep, each once even though main is imported back and fake_io twice
	size_t loaded = 0;
	for (const auto& [path, package] : fixture.program_info->packages) {
		if (!hemera::is_base_package(path)) {
			++loaded;
		}
	}
	EXPECT_EQ(loaded, 4u);
}

TEST(FrontEnd, ReportsMissingImport)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("missing_import"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4005);
}

TEST(FrontEnd, ReportsInvalidImportLocations)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture,
		scenario("import_locations"), scenario("imports/fake_std"));

	// One for each import, and nothing found for any of them
	ASSERT_EQ(errors.size(), 9u) << codes(errors);
	for (hemera::ErrorCode error : errors) {
		EXPECT_EQ(error, hemera::ErrorCode::E4042) << codes(errors);
	}
}

// An import without a location is std's package of its name, or base's when std has none.
TEST(FrontEnd, FindsBasePackagesWithoutALocation)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture,
		scenario("base_imports/main"), scenario("base_imports/fake_std"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

// A name both std and base have a package of needs its location written.
TEST(FrontEnd, ReportsImportInStdAndBase)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture,
		scenario("base_imports/clash"), scenario("base_imports/fake_std"));

	ASSERT_EQ(errors.size(), 1u) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4042);
}

TEST(FrontEnd, ReportsImportNameNotThePackages)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture,
		scenario("import_names"), scenario("imports/fake_std"));

	ASSERT_EQ(errors.size(), 1u) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4043);
}

TEST(FrontEnd, AcceptsIfChain)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("if_chain"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

TEST(FrontEnd, ReportsElseWithoutIf)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("stray_else"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4002);
}

static hemera::Declaration* find_declaration(FrontEndFixture& fixture,
	const std::filesystem::path& package, std::string_view name) {

	hemera::InternedString package_path = hemera::intern(std::filesystem::canonical(package).string());
	hemera::InternedString interned = hemera::intern(std::string(name));
	auto& declarations = fixture.program_info->names.declarations;
	auto iter = declarations.find(std::make_pair(package_path, interned));
	return iter == declarations.end() ? nullptr : iter->second;
}

TEST(FrontEnd, ResolvesNames)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("names_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	for (std::string_view name : { "LIMIT", "Node", "Pair", "use", "COUNT", "Item", "Shape", "Mode", "LIB_VALUE" }) {
		hemera::Declaration* declaration = find_declaration(fixture, scenario("names_ok"), name);
		ASSERT_NE(declaration, nullptr) << name;
		EXPECT_TRUE(declaration->resolved) << name;
	}
}

TEST(FrontEnd, ReportsUndeclaredName)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("undeclared"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4008);
}

TEST(FrontEnd, ReportsConstantCycle)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("constant_cycle"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4007);
}

TEST(FrontEnd, ReportsStructCycle)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("struct_cycle"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4007);
}

TEST(FrontEnd, ReportsDuplicateDeclaration)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("duplicate"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4009);
}

TEST(FrontEnd, EvaluatesIfConditions)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("if_constants"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	EXPECT_NE(find_declaration(fixture, scenario("if_constants"), "IN_KERNEL"), nullptr);
	EXPECT_EQ(find_declaration(fixture, scenario("if_constants"), "ONLY_LINUX"), nullptr);
}

TEST(FrontEnd, ReportsIfNeedingItsOwnDeclaration)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("if_needs_own_declaration"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4007);
}

TEST(FrontEnd, ReportsIfConditionThatIsNotBoolean)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("if_not_bool"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4010);
}

static std::filesystem::path hemera_root() {
	// apps/compiler/test/front_end/front_end_test.cpp
	return std::filesystem::path(__FILE__).parent_path().parent_path().parent_path()
		.parent_path().parent_path();
}

/*
 * Base is the interface to what the compiler provides, so the compiler doesn't read it.
 * This checks the names the compiler provides without an import against base/builtin.
 */
TEST(FrontEnd, BuiltinNamesMatchBase)
{
	std::set<std::string> in_base;
	// A name, then type parameters and tags like #no_context, if any, then its ::
	const std::regex declaration(R"(^([A-Za-z_][A-Za-z0-9_]*)\s*(\[[^\]]*\])?\s*(#[A-Za-z_]+\s*)*:)");
	for (const auto& entry : std::filesystem::directory_iterator(hemera_root() / "base" / "builtin")) {
		if (entry.path().extension() != ".hsc") {
			continue;
		}
		std::ifstream file(entry.path());
		std::string line;
		while (std::getline(file, line)) {
			std::smatch match;
			if (std::regex_search(line, match, declaration)) {
				in_base.insert(match[1].str());
			}
		}
	}
	ASSERT_FALSE(in_base.empty());

	std::set<std::string> in_compiler;
	for (std::string_view name : hemera::builtin_names()) {
		// The implicit context isn't declared in base
		if (name != "context") {
			in_compiler.insert(std::string(name));
		}
	}

	for (const std::string& name : in_base) {
		EXPECT_TRUE(in_compiler.contains(name)) << name << " is in base/builtin but not the compiler";
	}
	for (const std::string& name : in_compiler) {
		EXPECT_TRUE(in_base.contains(name)) << name << " is in the compiler but not base/builtin";
	}
}

// Each of runtime's names every file has is declared at the top of a file in base/runtime.
TEST(FrontEnd, RuntimeBuiltinNamesAreInRuntime)
{
	std::set<std::string> in_runtime;
	const std::regex declaration(R"(^([A-Za-z_][A-Za-z0-9_]*)\s*(\[[^\]]*\])?\s*:)");
	for (const auto& entry : std::filesystem::directory_iterator(hemera_root() / "base" / "runtime")) {
		if (entry.path().extension() != ".hsc") {
			continue;
		}
		std::ifstream file(entry.path());
		std::string line;
		while (std::getline(file, line)) {
			std::smatch match;
			if (std::regex_search(line, match, declaration)) {
				in_runtime.insert(match[1].str());
			}
		}
	}
	ASSERT_FALSE(in_runtime.empty());
	for (std::string_view name : hemera::runtime_builtin_names()) {
		EXPECT_TRUE(in_runtime.contains(std::string(name))) << name << " is in the compiler's list but not base/runtime";
	}
}

/*
 * Every std package loads, with its imports, and every name its declarations use is declared,
 * with nothing stalled.
 */
/*
 * Every declaration resolved to its type information: a type is laid out, and a function that
 * isn't generic has its signature. Constants' types may wait for type checking.
 */
static bool is_generic_function(const hemera::Declaration& declaration) {
	for (const hemera::ast::Node* child : declaration.node->children) {
		if (hemera::ast::NodeType::FUNCTION != child->node_type) {
			continue;
		}
		for (const hemera::ast::Node* part : child->children) {
			if (hemera::ast::NodeType::GENERIC_TAG == part->node_type) {
				return true;
			}
		}
	}
	return false;
}

static void expect_typed(FrontEndFixture& fixture, std::string_view where) {
	size_t types = 0;
	for (const hemera::Declaration& declaration : fixture.program_info->names.storage) {
		const std::string name(std::string_view(*declaration.name));
		EXPECT_TRUE(declaration.resolved) << where << ": " << name;
		if (hemera::DeclarationKind::TYPE == declaration.kind) {
			++types;
			ASSERT_NE(declaration.type_value, nullptr) << where << ": " << name;
			EXPECT_TRUE(declaration.type_value->complete) << where << ": " << name;
		}
		if (hemera::DeclarationKind::FUNCTION == declaration.kind && !is_generic_function(declaration)) {
			EXPECT_NE(declaration.value_type, nullptr) << where << ": " << name;
		}
	}
	EXPECT_GT(types, 0u) << where;
}

TEST(FrontEnd, ResolvesStd)
{
	hemera::disable_reporting_printing();
	const std::filesystem::path std_path = hemera_root() / "std";

	for (const auto& entry : std::filesystem::recursive_directory_iterator(std_path)) {
		if (!entry.is_directory()) {
			continue;
		}
		bool has_source = false;
		for (const auto& file : std::filesystem::directory_iterator(entry.path())) {
			if (file.path().extension() == ".hsc") {
				has_source = true;
			}
		}
		if (!has_source) {
			continue;
		}
		StringCacheGuard string_cache;
		FrontEndFixture fixture;
		std::vector<hemera::ErrorCode> errors = process_package(fixture, entry.path(), std_path);
		EXPECT_TRUE(errors.empty()) << entry.path().string() << ": " << codes(errors);
		expect_typed(fixture, entry.path().string());
	}
}

TEST(FrontEnd, ReportsDuplicateFunction)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("duplicate_function"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4009);
}

/*
 * docs/packages.md, Name Collision: the package's own name wins over its imports', a name only one
 * import declares can be used unqualified, and qualified names pick an import's.
 */
TEST(FrontEnd, ResolvesNameCollisions)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("collision_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	for (std::string_view name : { "USES_OWN", "USES_A", "QUALIFIED", "SHARED" }) {
		hemera::Declaration* declaration = find_declaration(fixture, scenario("collision_ok"), name);
		ASSERT_NE(declaration, nullptr) << name;
		EXPECT_TRUE(declaration->resolved) << name;
	}
}

// docs/compilation.md, The Top Level: a name the package's own #insert declares wins over an import's, once it's run
TEST(FrontEnd, ResolvesInsertedNameOverImport)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("insert_shadows_import"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	hemera::Declaration* declaration = find_declaration(fixture, scenario("insert_shadows_import"), "USES_OWN");
	ASSERT_NE(declaration, nullptr);
	EXPECT_TRUE(declaration->resolved);
}

TEST(FrontEnd, ReportsAmbiguousName)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("collision_ambiguous"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4012);
}

TEST(FrontEnd, EvaluatesIfConditionWithImportedName)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("if_uses_import"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	EXPECT_NE(find_declaration(fixture, scenario("if_uses_import"), "PICKED"), nullptr);
}

TEST(FrontEnd, ReportsIfDeclaringItsConditionsName)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("if_declares_used_import"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4007);
}

TEST(FrontEnd, ResolvesPackageNameOverBuiltin)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("builtin_shadow"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	for (std::string_view name : { "Result", "convert", "WIDTH" }) {
		hemera::Declaration* declaration = find_declaration(fixture, scenario("builtin_shadow"), name);
		ASSERT_NE(declaration, nullptr) << name;
		EXPECT_TRUE(declaration->resolved) << name;
	}
}

TEST(FrontEnd, ReportsBuiltinNameDeclaredByAnImport)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("builtin_ambiguous"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4012);
}

// docs/packages.md, Names and #if: an #if waits only for the #if chains that may provide its names
TEST(FrontEnd, DecidesIfChainsInDependencyOrder)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("if_chains_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	EXPECT_NE(find_declaration(fixture, scenario("if_chains_ok"), "PICKED"), nullptr);
	EXPECT_EQ(find_declaration(fixture, scenario("if_chains_ok"), "BAT"), nullptr);
}

TEST(FrontEnd, ReportsIfChainsThatNeedEachOther)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("if_chains_cycle"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4007);
}

TEST(FrontEnd, FindsNamesWithoutWaitingForUnrelatedImports)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("if_kernel"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	EXPECT_NE(find_declaration(fixture, scenario("if_kernel"), "HOSTED"), nullptr);
}

TEST(FrontEnd, ReportsNameMadeAmbiguousByAnIfImport)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("if_late_ambiguous"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4012);
}

// Base is built into the compiler, and every package of it resolves
TEST(FrontEnd, ResolvesBase)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("base_all"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	expect_typed(fixture, "base");
	size_t from_base = 0;
	for (const hemera::Declaration& declaration : fixture.program_info->names.storage) {
		if (hemera::is_base_package(declaration.package_path)) {
			EXPECT_TRUE(declaration.resolved) << std::string_view(*declaration.name);
			++from_base;
		}
	}
	EXPECT_GT(from_base, 100u);
}

// The type a type declaration in the "types" scenario is.
static hemera::TypeInfo* declared_type(FrontEndFixture& fixture, std::string_view name) {
	hemera::Declaration* declaration = find_declaration(fixture, scenario("types"), name);
	return declaration != nullptr ? declaration->type_value : nullptr;
}

static hemera::TypeInfoStruct* declared_struct(FrontEndFixture& fixture, std::string_view name) {
	hemera::TypeInfo* type = declared_type(fixture, name);
	return type != nullptr && hemera::TypeInfoVariant::STRUCT == type->variant
		? static_cast<hemera::TypeInfoStruct*>(type) : nullptr;
}

static std::vector<size_t> offsets(const hemera::TypeInfoStruct* type) {
	std::vector<size_t> result;
	for (const hemera::StructMember& member : type->members) {
		result.push_back(member.offset);
	}
	return result;
}

// docs/types.md, Memory Layout, and the layout rules for structs, unions and enums
TEST(FrontEnd, LaysOutTypes)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("types"));
	ASSERT_TRUE(errors.empty()) << codes(errors);

	struct Expected {
		std::string_view name;
		size_t size;
		size_t alignment;
		std::vector<size_t> offsets;
	};
	for (const Expected& expected : std::vector<Expected>{
		{ "Mixed", 24, 8, { 0, 4, 8, 16 } },
		{ "Packed", 5, 1, { 0, 1 } },
		{ "Aligned", 16, 16, { 0 } },
		{ "PackedAligned", 8, 4, { 0, 1 } },
		{ "Floats", 8, 1, { 0, 4 } },
		{ "MoreComplex", 8, 8, { 0, 0, 0, 0, 0 } },
		{ "MyVec3", 12, 4, { 0, 8 } },
		{ "Node", 32, 8, { 0, 8, 16 } },
		{ "UsesPair", 32, 8, { 0, 16 } },
		{ "Strings", 120, 8, { 0, 16, 24, 40, 80, 96, 112 } },
		{ "Layouts", 72, 8, { 0, 16, 32 } },
	}) {
		hemera::TypeInfoStruct* type = declared_struct(fixture, expected.name);
		ASSERT_NE(type, nullptr) << expected.name;
		EXPECT_TRUE(type->complete) << expected.name;
		EXPECT_EQ(type->size, expected.size) << expected.name;
		EXPECT_EQ(type->alignment, expected.alignment) << expected.name;
		EXPECT_EQ(offsets(type), expected.offsets) << expected.name;
	}

	// The layouts runtime describes are the builtins'
	hemera::TypeInfoStruct* layouts = declared_struct(fixture, "Layouts");
	ASSERT_NE(layouts, nullptr);
	EXPECT_EQ(layouts->members[0].member_type->size, hemera::BUILTIN_string->size);
	EXPECT_EQ(layouts->members[1].member_type->size, 16u);
	EXPECT_EQ(offsets(static_cast<hemera::TypeInfoStruct*>(layouts->members[2].member_type)),
		(std::vector<size_t>{ 0, 8, 16, 24 }));
	hemera::TypeInfoStruct* strings = declared_struct(fixture, "Strings");
	ASSERT_NE(strings, nullptr);
	EXPECT_EQ(strings->members[3].member_type->size, layouts->members[2].member_type->size);
	EXPECT_EQ(hemera::BUILTIN_any->size, 16u);

	// Enums
	auto suit = static_cast<hemera::TypeInfoEnum*>(declared_type(fixture, "Suit"));
	ASSERT_NE(suit, nullptr);
	EXPECT_EQ(suit->size, 1u);
	EXPECT_EQ(suit->backing_type, hemera::BUILTIN_u8);
	auto level = static_cast<hemera::TypeInfoEnum*>(declared_type(fixture, "LogLevel"));
	ASSERT_NE(level, nullptr);
	EXPECT_EQ(level->size, 8u);
	EXPECT_EQ(level->values, (std::vector<uint64_t>{ 0, 10, 20, 21 }));

	// Unions: the tag, then each variant's values
	auto shape = static_cast<hemera::TypeInfoUnion*>(declared_type(fixture, "Shape"));
	ASSERT_NE(shape, nullptr);
	EXPECT_EQ(shape->tag_type, hemera::BUILTIN_u8);
	EXPECT_EQ(shape->size, 16u);
	EXPECT_EQ(shape->alignment, 8u);
	ASSERT_EQ(shape->variants.size(), 3u);
	EXPECT_EQ(shape->variants[0].offsets, (std::vector<size_t>{ 4 }));
	EXPECT_EQ(shape->variants[1].offsets, (std::vector<size_t>{ 1, 8 }));
	EXPECT_TRUE(shape->variants[2].offsets.empty());

	// Optional values are instances of base/builtin's Optional
	const hemera::TypeInfo* maybe_int = hemera::get_base_type(declared_type(fixture, "MaybeInt"));
	ASSERT_NE(maybe_int, nullptr);
	EXPECT_EQ(maybe_int->variant, hemera::TypeInfoVariant::UNION);
	EXPECT_EQ(maybe_int->size, 16u);
	EXPECT_EQ(hemera::to_string(maybe_int), "Optional[int]");

	// Aliases
	EXPECT_TRUE(hemera::same_type(declared_type(fixture, "index"), hemera::BUILTIN_int));
	EXPECT_FALSE(hemera::same_type(declared_type(fixture, "counter"), hemera::BUILTIN_int));
	EXPECT_EQ(declared_type(fixture, "my_int")->size, 4u);
}

TEST(FrontEnd, TypesFunctionsAndConstants)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("types"));
	ASSERT_TRUE(errors.empty()) << codes(errors);

	auto handler = static_cast<hemera::TypeInfoFunction*>(declared_type(fixture, "Handler"));
	ASSERT_NE(handler, nullptr);
	EXPECT_EQ(hemera::to_string(handler), "fn(int, string) -> bool");

	hemera::Declaration* handle = find_declaration(fixture, scenario("types"), "handle");
	ASSERT_NE(handle, nullptr);
	auto function = static_cast<hemera::TypeInfoFunction*>(handle->value_type);
	ASSERT_NE(function, nullptr);
	ASSERT_EQ(function->input.size(), 3u);
	EXPECT_TRUE(function->input[1].is_escaping);
	EXPECT_TRUE(function->input[2].is_varargs);
	ASSERT_EQ(function->output.size(), 2u);
	EXPECT_EQ(std::string_view(*function->output[1].name), "count");
	EXPECT_EQ(function->output[1].type, hemera::BUILTIN_usize);
	EXPECT_TRUE(function->never_returns);

	auto value_type = [&](std::string_view name) {
		hemera::Declaration* declaration = find_declaration(fixture, scenario("types"), name);
		return declaration != nullptr ? declaration->value_type : nullptr;
	};
	EXPECT_EQ(hemera::to_string(value_type("intrinsic")), "fn(int) -> int");
	EXPECT_EQ(value_type("COUNT"), hemera::BUILTIN_u8);
	EXPECT_EQ(value_type("UNTYPED"), nullptr);
	EXPECT_EQ(value_type("SAME_AS_COUNT"), hemera::BUILTIN_u8);
	EXPECT_EQ(value_type("SUIT"), declared_type(fixture, "Suit"));
	EXPECT_EQ(hemera::to_string(value_type("BYTES")), "u8[3]");
}

// docs/directives.md, #externally_initialized and #section
TEST(FrontEnd, RecordsExternallyInitializedConstants)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("external_ok"));
	ASSERT_TRUE(errors.empty()) << codes(errors);

	hemera::Declaration* start = find_declaration(fixture, scenario("external_ok"), "START");
	ASSERT_NE(start, nullptr);
	EXPECT_TRUE(start->externally_initialized);
	ASSERT_NE(start->section, nullptr);
	EXPECT_EQ(std::string_view(*start->section), ".requests_start");
	EXPECT_EQ(hemera::to_string(start->value_type), "Marker");
	hemera::Declaration* plain = find_declaration(fixture, scenario("external_ok"), "PLAIN");
	ASSERT_NE(plain, nullptr);
	EXPECT_TRUE(plain->externally_initialized);
	EXPECT_EQ(plain->section, nullptr);
}

// docs/compilation.md, Build Checks: describing a package works out its constants' values only for code that names them
TEST(FrontEnd, NotesCodeNamingPackageConstants)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	{
		FrontEndFixture fixture;
		std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("package_constants/named"));
		ASSERT_TRUE(errors.empty()) << reported(errors);
		EXPECT_TRUE(fixture.program_info->names_package_constants);
	}
	{
		// Base's other fields, and another struct's constants, don't count
		FrontEndFixture fixture;
		std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("package_constants/unnamed"));
		ASSERT_TRUE(errors.empty()) << reported(errors);
		EXPECT_FALSE(fixture.program_info->names_package_constants);
	}
}

TEST(FrontEnd, ReportsSectionWithoutExternallyInitialized)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("section_alone"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4014);
}

TEST(FrontEnd, ReportsReadingExternallyInitializedAtCompileTime)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("external_in_if"));

	ASSERT_EQ(errors.size(), 1) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4010);
}

TEST(FrontEnd, ReportsTypeErrors)
{
	hemera::disable_reporting_printing();
	for (const auto& [name, expected] : std::vector<std::pair<std::string_view, hemera::ErrorCode>>{
		{ "not_a_type", hemera::ErrorCode::E4013 },
		{ "signed_enum", hemera::ErrorCode::E4014 },
		{ "generic_arguments", hemera::ErrorCode::E4014 },
	}) {
		StringCacheGuard string_cache;
		FrontEndFixture fixture;
		std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario(name));
		ASSERT_EQ(errors.size(), 1) << name << ": " << codes(errors);
		EXPECT_EQ(errors[0], expected) << name;
	}
}

// One error each, for the rules of docs/operators.md, docs/control_flow.md and docs/functions.md
TEST(FrontEnd, ReportsBodyErrors)
{
	hemera::disable_reporting_printing();
	for (const auto& [name, expected] : std::vector<std::pair<std::string_view, hemera::ErrorCode>>{
		{ "assign_constant", hemera::ErrorCode::E4016 },
		{ "assign_through_pointer", hemera::ErrorCode::E4016 },
		{ "assign_context", hemera::ErrorCode::E4016 },
		{ "mutable_pointer_into_context", hemera::ErrorCode::E4015 },
		{ "missing_return", hemera::ErrorCode::E4019 },
		{ "never_returns_finishes", hemera::ErrorCode::E4019 },
		{ "unreachable", hemera::ErrorCode::E4025 },
		{ "match_not_exhaustive", hemera::ErrorCode::E4026 },
		{ "wrong_arguments", hemera::ErrorCode::E4018 },
		{ "break_outside_loop", hemera::ErrorCode::E4022 },
		{ "for_directive", hemera::ErrorCode::E4020 },
		{ "type_mismatch", hemera::ErrorCode::E4015 },
		{ "unknown_member", hemera::ErrorCode::E4017 },
		{ "not_callable", hemera::ErrorCode::E4021 },
		{ "unbound_generic", hemera::ErrorCode::E4023 },
		{ "return_count", hemera::ErrorCode::E4004 },
		{ "no_context", hemera::ErrorCode::E4027 },
		{ "no_context_generic", hemera::ErrorCode::E4027 },
		{ "operator_types", hemera::ErrorCode::E4015 },
		{ "match_assigned", hemera::ErrorCode::E4020 },
		{ "call_without_context", hemera::ErrorCode::E4027 },
		{ "break_too_far", hemera::ErrorCode::E4022 },
		{ "assert_false", hemera::ErrorCode::E4010 },
		{ "compile_time_variable", hemera::ErrorCode::E4010 },
		{ "compile_time_cycle", hemera::ErrorCode::E4007 },
		{ "compile_time_assert", hemera::ErrorCode::E4010 },
		{ "compile_time_calls_error", hemera::ErrorCode::E4015 },
		{ "compile_time_assertion", hemera::ErrorCode::E4029 },
		{ "compile_time_trap", hemera::ErrorCode::E4029 },
		{ "file_data_missing", hemera::ErrorCode::E4028 },
		{ "file_data_not_string", hemera::ErrorCode::E4014 },
		{ "null_pointer", hemera::ErrorCode::E4015 },
		{ "default_mismatch", hemera::ErrorCode::E4015 },
		{ "foreign_with_body", hemera::ErrorCode::E4014 },
		{ "foreign_not_library", hemera::ErrorCode::E4014 },
		{ "foreign_convention", hemera::ErrorCode::E4014 },
		{ "foreign_hemera_callback", hemera::ErrorCode::E4014 },
		{ "secret_field_in_any", hemera::ErrorCode::E4037 },
		{ "link_name_alone", hemera::ErrorCode::E4014 },
		{ "link_name_empty", hemera::ErrorCode::E4014 },
		{ "variadic_after_not_foreign", hemera::ErrorCode::E4014 },
		// #writes_nothing is a trust given to a function, about what a call to it writes
		{ "writes_nothing_not_function", hemera::ErrorCode::E4014 },
		// #no_inline and #threaded_dispatch say how a body's code is generated
		{ "no_inline_not_function", hemera::ErrorCode::E4014 },
		{ "threaded_dispatch_foreign", hemera::ErrorCode::E4014 },
		{ "variadic_after_past_parameters", hemera::ErrorCode::E4014 },
		{ "variadic_after_narrow", hemera::ErrorCode::E4014 },
		{ "variadic_after_as_value", hemera::ErrorCode::E4014 },
		{ "stack_return_local", hemera::ErrorCode::E4030 },
		// A body with errors isn't taken to give back what it's given, so its callers aren't reported too
		{ "stack_after_undeclared", hemera::ErrorCode::E4008 },
		{ "stack_outlives_block", hemera::ErrorCode::E4030 },
		{ "stack_pointer_to_holder", hemera::ErrorCode::E4030 },
		{ "stack_escaping_argument", hemera::ErrorCode::E4030 },
		{ "stack_keeps_parameter", hemera::ErrorCode::E4030 },
		{ "stack_parameter_address", hemera::ErrorCode::E4030 },
		{ "stack_named_result", hemera::ErrorCode::E4030 },
		{ "stack_view_of_holders", hemera::ErrorCode::E4030 },
		{ "stack_string_bytes_escaping", hemera::ErrorCode::E4030 },
		{ "stack_unrestricted", hemera::ErrorCode::E4030 },
		{ "stack_scoped_store", hemera::ErrorCode::E4030 },
		{ "stack_scoped_loaded", hemera::ErrorCode::E4030 },
		// docs/directives.md, #assert: a function's variable isn't a constant
		{ "assert_local_variable", hemera::ErrorCode::E4010 },
		{ "stack_scoped_and_unrestricted", hemera::ErrorCode::E4014 },
		// docs/memory.md, Unrestricted Handles: made from a local pointer, and on what isn't a distinct alias of a pointer
		{ "stack_unrestricted_handle", hemera::ErrorCode::E4030 },
		{ "stack_unrestricted_plain_alias", hemera::ErrorCode::E4014 },
		{ "stack_unrestricted_not_pointer", hemera::ErrorCode::E4014 },
		{ "stack_scoped_field", hemera::ErrorCode::E4014 },
		{ "field_default_mismatch", hemera::ErrorCode::E4014 },
		{ "complex_ordered", hemera::ErrorCode::E4020 },
		// docs/types.md, Equality
		{ "equality_of_view", hemera::ErrorCode::E4020 },
		{ "quaternion_as_complex", hemera::ErrorCode::E4015 },
		{ "jmag_of_complex", hemera::ErrorCode::E4015 },
		// docs/functions.md, Variable Arguments
		{ "variadic_then_float", hemera::ErrorCode::E4014 },
		{ "variadic_groups_overlap", hemera::ErrorCode::E4014 },
		{ "variadic_between", hemera::ErrorCode::E4014 },
		{ "variadic_default_positional", hemera::ErrorCode::E4015 },
		// docs/operators.md: ~ of an untyped constant
		{ "complement_out_of_range", hemera::ErrorCode::E4015 },
		// docs/functions.md, Several Names in One Declaration
		{ "several_names_counts", hemera::ErrorCode::E4018 },
		// docs/types.md, Mutability: a pointer to a mut view
		{ "mut_view_pointer_read_only", hemera::ErrorCode::E4016 },
		// docs/types.md, Types Declared in Functions
		{ "local_type_outside_block", hemera::ErrorCode::E4008 },
		{ "stack_scoped_in_array_field", hemera::ErrorCode::E4014 },
		// Known before the struct's body is, which a slow #insert holds back
		{ "scoped_known_before_body", hemera::ErrorCode::E4014 },
		{ "owned_known_before_body", hemera::ErrorCode::E4035 },
		{ "fall_through_last", hemera::ErrorCode::E4002 },
		{ "stack_escaping_function", hemera::ErrorCode::E4015 },
		{ "stack_returned_through_call", hemera::ErrorCode::E4030 },
		{ "stack_unrestricted_result", hemera::ErrorCode::E4030 },
		{ "stack_return_variant_shorthand", hemera::ErrorCode::E4030 },
		{ "stack_unrestricted_all_results", hemera::ErrorCode::E4030 },
		{ "constraint_unknown", hemera::ErrorCode::E4014 },
		{ "derived_cycle", hemera::ErrorCode::E4007 },
		{ "alias_argument_count", hemera::ErrorCode::E4014 },
		{ "function_argument_wrong", hemera::ErrorCode::E4014 },
		{ "using_not_struct", hemera::ErrorCode::E4014 },
		{ "using_read_only", hemera::ErrorCode::E4016 },
		{ "mut_argument_read_only", hemera::ErrorCode::E4016 },
		{ "read_only_held", hemera::ErrorCode::E4015 },
		{ "owned_not_marked", hemera::ErrorCode::E4035 },
		/*
		 * Reached through a dynamic array, whose elements' bodies a slow #insert holds back, or round a cycle: the same
		 * whichever thread gets there first
		 */
		{ "owned_held_slow_instance", hemera::ErrorCode::E4035 },
		{ "owned_conditional_slow_instance", hemera::ErrorCode::E4035 },
		{ "owned_held_in_cycle", hemera::ErrorCode::E4035 },
		{ "thread_bound_slow_instance", hemera::ErrorCode::E4036 },
		{ "secret_in_slow_body", hemera::ErrorCode::E4037 },
		{ "stack_unrestricted_result_function", hemera::ErrorCode::E4015 },
		// docs/types.md, Characters: a character is a char or a u8, and a char value isn't a u8
		{ "character_not_i8", hemera::ErrorCode::E4015 },
		{ "char_value_not_byte", hemera::ErrorCode::E4015 },
		{ "character_field_default", hemera::ErrorCode::E4014 },
		{ "bounds_unchecked", hemera::ErrorCode::E4031 },
		{ "bounds_past_static", hemera::ErrorCode::E4031 },
		{ "bounds_constant_string", hemera::ErrorCode::E4031 },
		{ "bounds_constant_string_slice", hemera::ErrorCode::E4031 },
		{ "bounds_string_replaced", hemera::ErrorCode::E4031 },
		{ "bounds_wraps", hemera::ErrorCode::E4031 },
		{ "bounds_slice_backwards", hemera::ErrorCode::E4031 },
		{ "bounds_runaway", hemera::ErrorCode::E4031 },
		{ "bounds_scaled_past", hemera::ErrorCode::E4031 },
		{ "bounds_last_of_empty", hemera::ErrorCode::E4031 },
		{ "bounds_field_grown", hemera::ErrorCode::E4031 },
		{ "bounds_field_aliased", hemera::ErrorCode::E4031 },
		{ "bounds_index_changed", hemera::ErrorCode::E4031 },
		{ "bounds_sum_changed", hemera::ErrorCode::E4031 },
		{ "bounds_element_changed", hemera::ErrorCode::E4031 },
		{ "bounds_difference_wraps", hemera::ErrorCode::E4031 },
		{ "bounds_signed_modulus", hemera::ErrorCode::E4031 },
		// A signed result is at least 0 only when every return is proven to be
		{ "bounds_signed_result", hemera::ErrorCode::E4031 },
		{ "bounds_after_or_break", hemera::ErrorCode::E4031 },
		{ "bounds_deferred_write", hemera::ErrorCode::E4031 },
		// A #union's fields share bytes, so a store to one forgets the other; an if's branch past the count
		{ "bounds_union_overlap", hemera::ErrorCode::E4031 },
		{ "bounds_if_value_past", hemera::ErrorCode::E4031 },
		// A call to what calls a function that writes through its pointer forgets what's known through it
		{ "bounds_call_writes", hemera::ErrorCode::E4031 },
		{ "bounds_literal_call_writes", hemera::ErrorCode::E4031 },
		// What a call or a store writes, by type: a scalar through a pointer, an element's field, a count through runtime
		{ "bounds_pointer_writes_scalar", hemera::ErrorCode::E4031 },
		{ "bounds_call_writes_element", hemera::ErrorCode::E4031 },
		{ "bounds_reset_through_runtime", hemera::ErrorCode::E4031 },
		// What's known of a call's result, of base's array functions and of a guard is only what every path keeps
		{ "bounds_count_not_equal", hemera::ErrorCode::E4031 },
		{ "bounds_array_removed", hemera::ErrorCode::E4031 },
		{ "bounds_guard_leaky", hemera::ErrorCode::E4031 },
		// A variant's value, a bitwise or past the end, and a float clamped past it
		{ "bounds_variant_payload", hemera::ErrorCode::E4031 },
		{ "bounds_bitwise_past", hemera::ErrorCode::E4031 },
		{ "bounds_float_cast_past", hemera::ErrorCode::E4031 },
		// A call through a function value writes what a function named as one does, or anything when one comes from a cast
		{ "bounds_value_call_writes", hemera::ErrorCode::E4031 },
		{ "bounds_value_from_cast", hemera::ErrorCode::E4031 },
		{ "bounds_value_from_struct_cast", hemera::ErrorCode::E4031 },
		{ "bounds_value_from_array_cast", hemera::ErrorCode::E4031 },
		// A foreign function without #writes_nothing may write anything
		{ "bounds_foreign_writes", hemera::ErrorCode::E4031 },
		/*
		 * What a call leaves is only what every return proves, and lasts until something may change it: the same array
		 * again, another pointer that may be the same, a defer, a call to itself, or a struct's pointer back to itself
		 */
		{ "bounds_left_resized_again", hemera::ErrorCode::E4031 },
		{ "bounds_left_other_pointer", hemera::ErrorCode::E4031 },
		{ "bounds_left_returns_differ", hemera::ErrorCode::E4031 },
		{ "bounds_left_deferred", hemera::ErrorCode::E4031 },
		{ "bounds_left_recursive", hemera::ErrorCode::E4031 },
		{ "bounds_left_through_pointer", hemera::ErrorCode::E4031 },
		{ "bounds_store_through_pointer", hemera::ErrorCode::E4031 },
		// Only base's min, max and clamp are known to pick one of their values; a package's own min isn't
		{ "bounds_own_min", hemera::ErrorCode::E4031 },
		// Another package's constant, through a cast in this one, is proven past the end as a literal would be
		{ "bounds_other_constant", hemera::ErrorCode::E4031 },
		// A #run constant's value is proven past the end too, n - i - 1 may wrap, and a --- local's value isn't known
		{ "bounds_run_constant", hemera::ErrorCode::E4031 },
		{ "bounds_mirror_past", hemera::ErrorCode::E4031 },
		{ "bounds_uninitialized", hemera::ErrorCode::E4031 },
		// docs/types.md, Bounded Fields: what's stored past a field's #at_most, its address, and the directive misused
		{ "bounds_at_most_store", hemera::ErrorCode::E4048 },
		{ "bounds_at_most_grows", hemera::ErrorCode::E4048 },
		{ "bounds_at_most_address", hemera::ErrorCode::E4048 },
		{ "bounds_at_most_literal", hemera::ErrorCode::E4048 },
		{ "at_most_not_integer", hemera::ErrorCode::E4014 },
		{ "at_most_view", hemera::ErrorCode::E4014 },
		{ "at_most_default", hemera::ErrorCode::E4014 },
		{ "generic_value_variable", hemera::ErrorCode::E4010 },
		{ "generic_value_given_type", hemera::ErrorCode::E4010 },
		{ "generic_value_kind", hemera::ErrorCode::E4014 },
		// A default binds a compile-time parameter, so the chunk it makes has the default's size
		{ "generic_value_default_unfit", hemera::ErrorCode::E4015 },
		// base/intrinsics' generic atomics: only on integers and rawptr, and a store has no acquire
		{ "atomic_not_atomic", hemera::ErrorCode::E4032 },
		{ "atomic_store_acquire", hemera::ErrorCode::E4017 },
		// docs/compilation.md, Code Values
		{ "quote_unspliceable", hemera::ErrorCode::E4014 },
		{ "insert_not_code", hemera::ErrorCode::E4015 },
		{ "insert_statements_as_expression", hemera::ErrorCode::E4014 },
		{ "insert_undeclared_in_code", hemera::ErrorCode::E4008 },
		{ "insert_top_level_expression", hemera::ErrorCode::E4014 },
		{ "insert_wrong_members", hemera::ErrorCode::E4014 },
		{ "insert_needs_itself", hemera::ErrorCode::E4007 },
		{ "insert_shadows_builtin", hemera::ErrorCode::E4012 },
		{ "name_not_identifier", hemera::ErrorCode::E4029 },
		// docs/compilation.md, Macros
		{ "macro_call_not_macro", hemera::ErrorCode::E4039 },
		{ "macro_expands_forever", hemera::ErrorCode::E4039 },
		{ "macro_local_hidden", hemera::ErrorCode::E4008 },
		// docs/functions.md, Nesting Functions
		{ "nested_uses_outer_local", hemera::ErrorCode::E4008 },
		// docs/types.md, Mutability
		{ "view_read_only", hemera::ErrorCode::E4016 },
		{ "view_from_read_only", hemera::ErrorCode::E4016 },
		{ "view_loses_read_only", hemera::ErrorCode::E4016 },
		{ "mut_changes_nothing", hemera::ErrorCode::E4014 },
		{ "dynamic_array_parameter", hemera::ErrorCode::E4016 },
		{ "rawptr_read_only", hemera::ErrorCode::E4015 },
		// docs/types.md, Relative Pointers and Endian-Specific Types
		{ "relative_copied", hemera::ErrorCode::E4040 },
		{ "relative_parameter", hemera::ErrorCode::E4040 },
		{ "relative_assigned_whole", hemera::ErrorCode::E4040 },
		{ "relative_to_stack", hemera::ErrorCode::E4030 },
		{ "endian_compound", hemera::ErrorCode::E4020 },
		{ "endian_from_native", hemera::ErrorCode::E4015 },
		// docs/memory.md, Scoped Structs
		{ "scoped_dynamic_local", hemera::ErrorCode::E4014 },
		// docs/operators.md, Optional operators
		{ "result_test_on_optional", hemera::ErrorCode::E4020 },
		// docs/control_flow.md, Compute Blocks
		{ "give_outside_compute", hemera::ErrorCode::E4022 },
		{ "compute_falls_through", hemera::ErrorCode::E4019 },
		{ "give_in_defer", hemera::ErrorCode::E4022 },
		{ "give_wrong_type", hemera::ErrorCode::E4015 },
		// docs/control_flow.md, Match
		{ "match_on_cstring", hemera::ErrorCode::E4020 },
		// docs/operators.md, Casting operators: an address casts only to and from an integer, an enum or an address
		{ "cast_float_to_pointer", hemera::ErrorCode::E4020 },
		{ "cast_pointer_to_float", hemera::ErrorCode::E4020 },
		{ "cast_bool_to_pointer", hemera::ErrorCode::E4020 },
		{ "cast_pointer_to_bool", hemera::ErrorCode::E4020 },
		{ "cast_untyped_float_to_pointer", hemera::ErrorCode::E4020 },
		{ "cast_untyped_string_to_pointer", hemera::ErrorCode::E4020 },
		// docs/documentation.md: malformed, and not matching what it documents
		{ "doc_unknown_tag", hemera::ErrorCode::E3034 },
		{ "doc_unnamed_param", hemera::ErrorCode::E3034 },
		{ "doc_documents_nothing", hemera::ErrorCode::E3034 },
		{ "doc_twice", hemera::ErrorCode::E3034 },
		{ "doc_param_not_there", hemera::ErrorCode::E4041 },
		{ "doc_tparam_not_there", hemera::ErrorCode::E4041 },
		{ "doc_error_not_there", hemera::ErrorCode::E4041 },
		{ "doc_error_without_result", hemera::ErrorCode::E4041 },
		{ "doc_return_not_named", hemera::ErrorCode::E4041 },
		{ "doc_return_too_many", hemera::ErrorCode::E4041 },
		// docs/operators.md: or_else's block has to leave where a value is unwrapped
		{ "or_else_block_continues", hemera::ErrorCode::E4015 },
		// docs/types.md, Static Arrays: .{} is an array's zeros, with nothing in it
		{ "array_zero_with_values", hemera::ErrorCode::E4015 }
	}) {
		StringCacheGuard string_cache;
		FrontEndFixture fixture;
		std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("body_errors") / name);
		ASSERT_EQ(errors.size(), 1) << name << ": " << codes(errors);
		EXPECT_EQ(errors[0], expected) << name;
	}
}

/*
 * docs/types.md, What a Call Keeps: an index or slice proven before a call that may write what it needs, and not after,
 * says which call forgot it, on either path that reaches it; one never proven, after a call that writes nothing, says
 * nothing of calls.
 */
TEST(FrontEnd, NamesTheCallThatForgotABound)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("bounds_note_after_call"));
	ASSERT_EQ(errors.size(), 3) << codes(errors);
	for (hemera::ErrorCode error : errors) {
		EXPECT_EQ(error, hemera::ErrorCode::E4031);
	}
	const std::vector<std::string>& messages = *hemera::error_messages();
	ASSERT_EQ(messages.size(), 3);
	std::string all;
	size_t noted = 0;
	for (const std::string& message : messages) {
		all += message + "\n";
		noted += message.find("forgotten by") != std::string::npos ? 1 : 0;
	}
	EXPECT_EQ(noted, 2) << all;
	for (std::string_view expected : {
		"what was known of the index was forgotten by the call to grow on line 23, which may write it "
			"(docs/types.md, What a Call Keeps)",
		"what was known of the end was forgotten by the call to grow on line 39, which may write it",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

/*
 * docs/types.md, What a Call Keeps: a function whose body has an error is taken to write nothing, and an index that
 * needs what it gives isn't reported, so one error doesn't bring others that go with it; one that's wrong anyway is.
 */
TEST(FrontEnd, ReportsNoBoundsForAnotherBodysError)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("bounds_beside_error"));
	ASSERT_EQ(errors.size(), 2) << codes(errors);
	EXPECT_EQ(std::ranges::count(errors, hemera::ErrorCode::E4015), 1) << codes(errors);
	EXPECT_EQ(std::ranges::count(errors, hemera::ErrorCode::E4031), 1) << codes(errors);
}

// docs/types.md, Bounds Checking: what's proven
TEST(FrontEnd, ProvesIndexesInBounds)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("bounds_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

/*
 * docs/types.md, What a Call Keeps: checked for Linux, whose heap maps pages with a system call, growing one array
 * through the allocator keeps what's known of another's count, as base's map_pages and unmap_pages are #writes_nothing
 */
TEST(FrontEnd, KeepsBoundsAcrossLinuxAllocations)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	hemera::reset_reporting_storage();
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("bounds_linux_allocator"));
	options.os = hemera::OSType::Linux;
	hemera::kick_off_processing(fixture.program_info, &options);

	const std::vector<hemera::ErrorCode>& errors = *hemera::error_list();
	EXPECT_TRUE(errors.empty()) << codes(errors);
}

/*
 * docs/types.md, What a Call Keeps: a count a call leaves through array_reserve is still known with an unused
 * constrained generic beside it, whose body calls a generic for its own type parameters, and an allocator of the
 * program's own that counts in a field atomically; neither makes Allocator.function write anything
 */
TEST(FrontEnd, KeepsBoundsBesideGenericsAndCountingAllocators)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("bounds_beside_generics_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

// docs/types.md, What a Call Keeps: a cast of what has a function already makes no new one
TEST(FrontEnd, KeepsBoundsPastAnUnwrappedFunction)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("bounds_value_unwrapped_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

// A dynamic array made as they're made has an allocator the program has, which doesn't write what it isn't given.
TEST(FrontEnd, KeepsBoundsPastAnArraysAllocator)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("bounds_value_array_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

// docs/memory.md, Pointers to the Stack: what's allowed
TEST(FrontEnd, AllowsStackPointersThatDontEscape)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("stack_pointers_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

/*
 * Structs held on the heap by themselves or each other, and one held there while its slow body is made on another
 * thread: checking for #owned and #scoped fields neither goes round forever nor reads a body being made
 */
TEST(FrontEnd, AllowsStructsHeldOnTheHeapBeforeTheyreMade)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("held_on_heap_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

/*
 * docs/types.md, Compile-Time Parameters: one a call leaves out takes its default, worked out in the function's own
 * package, as base/intrinsics' generic atomics take sequentially consistent
 */
TEST(FrontEnd, BindsCompileTimeDefaults)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("compile_time_defaults"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

// docs/types.md, Constraints: generics used with what they need
TEST(FrontEnd, AllowsSatisfiedConstraints)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("constraints_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

/*
 * Each use of a generic its constraints don't allow, reported where it's used, with why: what each
 * requirement found, the alternatives of an || or require_any, only the first part of an && that failed,
 * a generic alias's own where clause, and a type's size, from size_of of the type value a constraint is given.
 */
TEST(FrontEnd, ReportsUnsatisfiedConstraints)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("constraints_unsatisfied"));
	ASSERT_EQ(errors.size(), 8) << codes(errors);
	for (hemera::ErrorCode error : errors) {
		EXPECT_EQ(error, hemera::ErrorCode::E4032);
	}
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"count_of[Point] can't be made\n    T = Point isn't HasCount\n        HasCount: Point is a struct without a field count; give Point a count: usize",
		"largest[char] can't be made\n    T = char isn't compiler.Ordered && (compiler.Integer || compiler.Float)\n"
			"        Integer: char is a character, not an integer\n        Float: char is a character, not a float",
		"Buffer[int, 0] can't be made\n    where compiler.AtLeastOne(capacity) && compiler.PowerOfTwo(capacity) isn't satisfied\n"
			"        AtLeastOne: 0 holds nothing; it needs to be at least 1\n",
		"Buffer[int, 6] can't be made\n    where compiler.AtLeastOne(capacity) && compiler.PowerOfTwo(capacity) isn't satisfied\n"
			"        PowerOfTwo: 6 isn't a power of two",
		"Buffer[Point, 4] can't be made\n    T = Point isn't compiler.Equatable\n        Equatable: Point is a struct, which has no ==",
		"show[Point] can't be made\n    T = Point isn't Formattable\n        Formattable: none of these holds: Point is a struct, not an integer, "
			"or Point is a struct, not a float, or Point isn't a character",
		"SmallBuffer[int, 128] can't be made\n    where Small(capacity) isn't satisfied\n        Small: 128 is more than a SmallBuffer holds",
		"word_of[u128] can't be made\n    T = u128 isn't FitsInWord\n        FitsInWord: u128 is 16 bytes, more than a word",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

// docs/types.md, Checked Bodies: constrained generics' bodies, checked once with what their constraints promise
TEST(FrontEnd, AllowsBodiesUsingWhatsPromised)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("checked_bodies_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

/*
 * Each use of what a constrained generic's constraints don't promise, reported in its body whether
 * anything calls it or not, with what would promise it: an operator, a field, a loop, and a call to a
 * generic whose constraints the caller's don't cover.
 */
TEST(FrontEnd, ReportsWhatsNotPromised)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("checked_bodies_unpromised"));
	ASSERT_EQ(errors.size(), 8) << codes(errors);
	for (hemera::ErrorCode error : errors) {
		EXPECT_EQ(error, hemera::ErrorCode::E4033);
	}
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"arithmetic on T, which total's constraints don't promise; constrain T with compiler.Numeric",
		"ordering on T, which smaller's constraints don't promise; constrain T with compiler.Ordered",
		"an integer operator on T, which odd's constraints don't promise; constrain T with compiler.Integer",
		".count on T, which count_of's constraints don't promise; promise it with compiler.require_field(T, \"count\", ...) in a constraint",
		"a for loop on C, which each's constraints don't promise; constrain it with compiler.ViewOf(C, ...)",
		"largest[T] needs what pick's constraints don't promise\n    T needs Integer(T)\n    T needs Float(T)",
		"writing through a pointer on T, which overwrite's constraints don't promise; constrain T with compiler.Mutable",
		"scaled[factor] needs what other's constraints don't promise\n    its where clause needs PowerOfTwo(factor)",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

/*
 * Format strings written in place, checked against their values (docs/format_strings.md): a placeholder
 * without a value, %0, options that aren't well formed, and options the value's type can't take.
 */
TEST(FrontEnd, ChecksFormatStrings)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("format_unfit"));
	ASSERT_EQ(errors.size(), 8) << codes(errors);
	for (hemera::ErrorCode error : errors) {
		EXPECT_EQ(error, hemera::ErrorCode::E4034);
	}
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"% is for value 2, but there is only 1",
		"%{08q} has options that aren't well formed",
		"%0 names no value: values are numbered from %1",
		"%{x} is written as a number in base 16, which string isn't",
		"%{+} gives a number a sign or zeros, but string isn't one",
		"%{#} has #, for a 0x, 0b or 0o prefix with x, X, b or o, or to keep a float's point with a precision, e or g",
		"%{.2} has a precision, which is for floats and strings, not int",
		"%{e} is written as a float in scientific notation, which int isn't",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

/*
 * A #format(...) parameter's string, checked against the parameters it names, and #format naming what isn't another
 * parameter or put on what isn't a string.
 */
TEST(FrontEnd, ChecksFormatParameters)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("format_parameters"));
	EXPECT_EQ(std::count(errors.begin(), errors.end(), hemera::ErrorCode::E4034), 2) << codes(errors);
	EXPECT_EQ(std::count(errors.begin(), errors.end(), hemera::ErrorCode::E4014), 2) << codes(errors);
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"%3 is for value 3, but there are only 2",
		"%1{.2} has a precision, which is for floats and strings, not int",
		"#format names missing, which isn't another of the function's parameters",
		"#format is for a string parameter, a format string",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

/*
 * Owners that aren't released or moved on every path, or are used once they were (docs/memory.md, Owned
 * Types): each reported where it's found, with what to do about it.
 */
TEST(FrontEnd, ChecksOwners)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("owned_errors"));
	ASSERT_EQ(errors.size(), 18) << reported(errors);
	for (hemera::ErrorCode error : errors) {
		EXPECT_EQ(error, hemera::ErrorCode::E4035);
	}
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"a still owns its value where its scope ends, at line 28: release it, like defer compiler.release(a), mark it #release, or move it",
		"a is used after it was moved or released, at line 34",
		"this gives an owned value that nothing keeps: keep it, or release it",
		"a still owns its value on one path to here, but not on another: move or release it on both",
		"a is moved or released each time around this loop, so the next time around it has nothing",
		"a still owns its value: release or move it before giving it another",
		"a is #release, so it's released where its scope ends and can't be moved",
		"this moves an owned value out of what holds it, which still would: take it out with compiler.take(&...)",
		"file is part of what it came from, only borrowed here",
		"files still owns its value where its scope ends, at line 77: release its elements and it with runtime.array_release(files, ...)",
		"a still owns its value on one path to here, but not on another: move or release it on both",
		"a is used after it was moved or released, at line 88",
		"file still owns its value where its scope ends, at line 112",
		"a is used after it was moved or released, at line 120",
		"slot still owns its value where its scope ends, at line 135",
		"file is part of what it came from, only borrowed here",
		"a is moved or released each time around this loop, so the next time around it has nothing",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

/*
 * f()? as a statement where only f's error is owned keeps nothing, since the error is returned (docs/memory.md, Owned
 * Types): unwrapping what owns nothing may be dropped
 */
TEST(FrontEnd, AllowsDroppingUnwrapsThatOwnNothing)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("owned_unwrap_ok"));

	EXPECT_TRUE(errors.empty()) << reported(errors);
}

/*
 * A function that states its type gets the type's defaults and can't change them (docs/functions.md,
 * Defaults in Function Types): one repeating the type's default and one inheriting it are fine; one
 * changing it, one adding a default the type lacks, and one changing a type written out aren't.
 */
TEST(FrontEnd, KeepsStatedTypesDefaults)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("stated_type_defaults"));
	ASSERT_EQ(errors.size(), 3) << codes(errors);
	for (hemera::ErrorCode error : errors) {
		EXPECT_EQ(error, hemera::ErrorCode::E4038);
	}
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"different's default for b isn't its stated type's: leave it out to use the type's, or leave out the type",
		"extra gives b a default its stated type doesn't: leave out the type to give it one",
		"written_out's default for b isn't its stated type's",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

/*
 * A declared function type's defaults are checked against their parameters where the type is declared, once,
 * however many calls leave them out, and whether any does (docs/functions.md, Defaults in Function Types).
 */
TEST(FrontEnd, ChecksFunctionTypesDefaults)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("type_default_unfit"));
	ASSERT_EQ(errors.size(), 2) << codes(errors);
	for (hemera::ErrorCode error : errors) {
		EXPECT_EQ(error, hemera::ErrorCode::E4015);
	}
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	EXPECT_NE(all.find("this default needs int, not a string"), std::string::npos) << all;
	EXPECT_NE(all.find("this default needs bool"), std::string::npos) << all;
}

/*
 * A field's default can be a float literal, arithmetic on constant floats, or an array or struct literal of constants,
 * for a fixed array field or one whose type is an alias of one (docs/types.md, Default Values).
 */
TEST(FrontEnd, ChecksConstantFieldDefaults)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("constant_field_defaults"));
	EXPECT_TRUE(errors.empty()) << codes(errors);
}

// Each field whose default isn't a constant of its type is reported, not only the first (docs/types.md, Default Values).
TEST(FrontEnd, ReportsEveryUnsupportedFieldDefault)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("constant_field_defaults_unsupported"));
	ASSERT_EQ(errors.size(), 6) << codes(errors);
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	EXPECT_EQ(std::count(errors.begin(), errors.end(), hemera::ErrorCode::E4010), 3) << all;
	EXPECT_NE(all.find("A mut u8[] could change this array"), std::string::npos) << all;
	EXPECT_NE(all.find("can't call a function"), std::string::npos) << all;
	EXPECT_NE(all.find("can't run code"), std::string::npos) << all;
	EXPECT_NE(all.find("a float can't be the default of a int field"), std::string::npos) << all;
}

/*
 * Values that can't leave their thread given to what sends them to another (docs/multitasking.md, Values
 * That Stay on Their Thread): a type marked #thread_bound, one bound by its argument, one reached through
 * a pointer, and one given to a #crosses_threads parameter of the program's own. One not bound can go.
 */
TEST(FrontEnd, KeepsThreadBoundValues)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("thread_bound"));
	ASSERT_EQ(errors.size(), 4) << codes(errors);
	for (hemera::ErrorCode error : errors) {
		EXPECT_EQ(error, hemera::ErrorCode::E4036);
	}
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"ptr[mut Count] reaches Count, which is #thread_bound, so it can't be given to data, which goes to another thread",
		"ptr[mut Shared[false]] reaches Shared[false], which is #thread_bound, so it can't be given to data",
		"ptr[mut Holder] reaches Count, which is #thread_bound, so it can't be given to data",
		"ptr[mut Count] reaches Count, which is #thread_bound, so it can't be given to value, which goes to another thread",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

/*
 * Integer literals out of range of the type they become (docs/types.md, Number Formats): one given a
 * type, a negative given to an unsigned one, one defaulting to int, a range's bound, an argument, a
 * result, a field, an operand beside a typed one, and one too large for any integer. Operators on known
 * integers and named constants are worked out and checked the same way, and dividing by a known zero
 * is an error. Those in range aren't, even when their parts aren't.
 */
TEST(FrontEnd, ChecksIntegerRanges)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("integer_ranges"));
	ASSERT_EQ(errors.size(), 21) << codes(errors);
	for (hemera::ErrorCode error : errors) {
		EXPECT_EQ(error, hemera::ErrorCode::E4015);
	}
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"128 is out of i8's range, -128 to 127",
		"300 is out of u8's range, 0 to 255",
		"-1 is out of u32's range, 0 to 4294967295",
		"-129 is out of i8's range, -128 to 127",
		"18446744073709551615 is out of int's range, -9223372036854775808 to 9223372036854775807",
		"0x1_0000_0000_0000_0000 is too large for any integer",
		"256 is out of u8's range, 0 to 255",
		"300 is out of u8's range, 0 to 255",
		"200 is out of i8's range, -128 to 127",
		"-300 is out of i8's range, -128 to 127",
		"this is too large for any integer",
		"dividing by zero, which is known here",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

/*
 * Vectors used wrongly (docs/types.md, Vectors): lanes, counts, a lane chosen at run time or out of
 * range, operators that don't apply, intrinsics given what they can't take, an x86_64 immediate that
 * isn't a constant, and #target_features with a +.
 */
// Matrices (docs/types.md, Matrices): their types, literals, indexes, products and builtins.
TEST(FrontEnd, ChecksMatrices)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("matrix_errors"));
	ASSERT_EQ(errors.size(), 11) << codes(errors);
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"a matrix has 1 to 4 rows and 1 to 4 columns, not 5 and 4",
		"a matrix's elements are integers or floats of the target's byte order, not string",
		"matrix[f32, 2, 2] is written with all 4 elements, row by row, not 3",
		"an element of matrix[f32, 2, 2] is m[row, column]",
		"matrix[f32, 2, 3] can't multiply matrix[f32, 2, 3]: its columns are 3, and the other's rows 2",
		"multiplies an array of 3 f32 on its right, not f32[2]",
		"a matrix adds and subtracts a matrix of its own type",
		"transpose takes a matrix, not the integer 3",
		"identity takes a matrix type",
		"compare with == and != only",
		"this gives matrix[f32, 2, 3], which isn't matrix[f32, 2, 2]",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

// A matrix's row and column are each proven in bounds, as an array's index is.
TEST(FrontEnd, ChecksMatrixBounds)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("matrix_bounds"));
	ASSERT_EQ(errors.size(), 2) << codes(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4031);
	EXPECT_EQ(errors[1], hemera::ErrorCode::E4031);
}

/*
 * docs/types.md, Bounds Checking: an interpreter's loop, two loops around a switch of 300 cases, each defining a u32
 * local of its own and indexing 256 registers with it, is proven in time that grows about linearly with the cases. The
 * proofs once grew with the cube of them, as each case's local became a term of every proof in the loop: 200 cases
 * took over 4 minutes. The default case's index, which can be past the registers, is still reported.
 */
TEST(FrontEnd, ProvesASwitchInALoopQuickly)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	constexpr int CASES = 300;
	std::string source = "package switch_in_loop\n\n"
		"touch :: fn(p : ptr[mut i64]) {\n    p^ += 1\n}\n\n"
		"run :: fn(code : u32[], regs : ptr[mut i64[256]], state : ptr[mut i64]) -> i64 {\n"
		"    total : i64 = 0\n    pc : usize = 0\n"
		"    loop {\n        loop {\n"
		"            if pc >= code.count {\n                return total\n            }\n"
		"            i := code[pc]\n            pc += 1\n            op := i & 1023\n"
		"            switch op {\n";
	for (int c = 0; c < CASES; ++c) {
		source += std::format("                case {}:\n", c);
		source += std::format("                    a{} := (i >> {}) & 255\n", c, 8 + c % 16);
		source += std::format("                    regs[a{}] += {}\n", c, c);
		source += std::format("                    if regs[a{}] > {} {{\n                        touch(state)\n", c, c);
		if (c % 7 == 3) {
			source += "                        break 3\n";
		}
		source += "                    }\n";
		source += "                    total += regs[(i >> 20) & 255]\n";
	}
	source += "                case _:\n                    total += regs[i & 511]\n"
		"            }\n        }\n    }\n    return total\n}\n\n"
		"main :: fn() -> int {\n    regs : i64[256]\n    code : u32[4]\n    state : i64 = 0\n"
		"    return cast[int](run(code[..], &regs, &state))\n}\n";
	const std::filesystem::path folder = std::filesystem::temp_directory_path()
		/ std::format("hemera_switch_in_loop_{}", std::chrono::steady_clock::now().time_since_epoch().count());
	std::filesystem::create_directories(folder);
	{
		std::ofstream file(folder / "main.hsc", std::ios::binary);
		file << source;
	}

	const auto began = std::chrono::steady_clock::now();
	std::vector<hemera::ErrorCode> errors = process_package(fixture, folder);
	const auto took = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - began);
	std::filesystem::remove_all(folder);

	ASSERT_EQ(errors.size(), 1) << reported(errors);
	EXPECT_EQ(errors[0], hemera::ErrorCode::E4031);
	// Under a second in a Release build and a few in a Debug one; cubic growth takes many minutes
	EXPECT_LT(took.count(), 60000) << "checking took " << took.count() << " ms";
}

// Arrays as vectors (docs/types.md, Arrays as Vectors): swizzles' letters, what's assigned through, arithmetic's types.
TEST(FrontEnd, ChecksArraysAsVectors)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("array_arithmetic_errors"));
	ASSERT_EQ(errors.size(), 12) << codes(errors);
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"f32[4] has no member xg",
		"f32[3] has no member w",
		"f32[4] has no member xyzwx",
		"f32[2] isn't a location to assign to",
		"& needs a location",
		"Point3 and f32[3] don't go together",
		"f32[3] and f64[3] don't go together",
		"% and %% are on integers, not f32",
		"a string can't go with every element of f32[3]",
		"f32[3] values can't be ordered",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

TEST(FrontEnd, ChecksVectors)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("vector_errors"));
	ASSERT_EQ(errors.size(), 16) << codes(errors);
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"#target_features names the features to add",
		"a vector's lanes are integers or floats of up to 64 bits, or bools, not string",
		"a vector has a power of two lanes, at most 64 bytes in all, not 3 of u32",
		"not 16 of u64",
		"a lane of Words is chosen by a constant from 0 to 3",
		"Words and vector[u32, 8] don't go together",
		"Words and u64 don't go together",
		"since integer division isn't on vectors yet",
		"v128 only takes &, | and ~",
		"Words takes all 4 lanes, not 2",
		"intrinsics.rotate_lanes takes a constant count, from 0 to 3",
		"intrinsics.reduce_add takes a vector of integers, not vector[f32, 4]",
		"intrinsics.byte_swap takes an integer of 2 bytes or more",
		"aes_key_assist's round constant is part of the instruction, so it's a constant",
		"4294967296 is out of u32's range",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

/*
 * Secrets where they could leak (docs/memory.md, Secrets): a branch, a loop's count, an index, a division,
 * &&'s right side, a match, a parameter, an assignment, a pointer and a result that aren't #secret, a
 * function taking one without #constant_time, and #secret on an alias that isn't distinct. What's allowed
 * isn't reported, and #constant_time without a secret is warned about.
 */
TEST(FrontEnd, ChecksSecrets)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("secret_errors"));
	ASSERT_EQ(errors.size(), 14) << codes(errors);
	std::string all;
	for (const std::string& message : *hemera::error_messages()) {
		all += message + "\n";
	}
	for (std::string_view expected : {
		"only a distinct alias is #secret",
		"a secret can't decide if's condition",
		"a secret can't decide how many times a loop runs",
		"a secret can't decide which element is read",
		"a secret can't be divided or divide",
		"a secret can't decide whether the right side runs",
		"a secret can't decide which arm of a match runs",
		"value isn't a #secret type, so a secret can't go there",
		"what's assigned to isn't a #secret type",
		"a pointer to u8[4] would lose that this is a secret",
		"a cast from ptr[Key] to ptr[u8] would read a secret as public",
		"the result isn't a #secret type",
		"unmarked takes or gives a secret, so it's marked #constant_time",
	}) {
		EXPECT_NE(all.find(expected), std::string::npos) << expected << "\n\nin:\n" << all;
	}
}

TEST(FrontEnd, ChecksBodies)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("bodies_ok"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

/*
 * compiler.report's diagnostics are printed with their prefix and code, and counted as E4029 and W4001; one that breaks
 * its rules is a hemera:E4029 error in its place. #package_name and #line give the package's name and the line.
 */
TEST(FrontEnd, ReportsCodedDiagnostics)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	hemera::ReportScope scope;
	hemera::set_report_scope(&scope);
	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("coded_reports"));
	hemera::set_report_scope(nullptr);
	const std::string reported = scope.output + scope.errors_output;

	EXPECT_NE(reported.find("coded_reports.hsc(10,"), std::string::npos) << reported;
	EXPECT_NE(reported.find("warning coded_reports:W0001: warned at line 10"), std::string::npos) << reported;
	EXPECT_NE(reported.find("error fonts:E0042: an error of fonts'"), std::string::npos) << reported;
	for (const char* wrong : { "the code \"E0001\" isn't W", "the prefix hemera is the compiler's own",
		"the prefix \"two words\" isn't a name", "the code \"W-1\" isn't W" }) {
		EXPECT_NE(reported.find(wrong), std::string::npos) << wrong << "\n" << reported;
	}
	EXPECT_EQ(std::count(errors.begin(), errors.end(), hemera::ErrorCode::E4029), 5) << codes(errors);
	EXPECT_EQ(errors.size(), 5u) << codes(errors);
	EXPECT_EQ(std::count(hemera::warning_list()->begin(), hemera::warning_list()->end(), hemera::WarningCode::W4001), 1);
}

// #caller_location outside a parameter's default is an error (E4014), once; as a default, typed or not, it's fine
TEST(FrontEnd, KeepsCallerLocationToDefaults)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("caller_location_misused"));
	EXPECT_EQ(errors, std::vector<hemera::ErrorCode>{ hemera::ErrorCode::E4014 }) << codes(errors);
}

/*
 * Which warnings are shown: the package's ALLOWED_WARNINGS hides W2002 in it, and std's warnings are hidden in a build
 * of another package, leaving main's W2001; which the build can allow, deny as an error (E4045) keeping its code, or
 * allow and deny at once, when allowing wins.
 */
TEST(FrontEnd, AllowsAndDeniesWarnings)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	using Warnings = std::vector<hemera::WarningCode>;
	using Errors = std::vector<hemera::ErrorCode>;
	const auto main = scenario("warning_rules/main");
	const auto fake_std = scenario("warning_rules/fake_std");
	{
		FrontEndFixture fixture;
		EXPECT_EQ(process_package(fixture, main, fake_std), Errors{});
		EXPECT_EQ(*hemera::warning_list(), Warnings{ hemera::WarningCode::W2001 });
	}
	{
		FrontEndFixture fixture;
		EXPECT_EQ(process_package(fixture, main, fake_std, { "hemera:W2001" }), Errors{});
		EXPECT_EQ(*hemera::warning_list(), Warnings{});
	}
	{
		FrontEndFixture fixture;
		hemera::ReportScope scope;
		hemera::set_report_scope(&scope);
		Errors errors = process_package(fixture, main, fake_std, {}, { "*" });
		hemera::set_report_scope(nullptr);
		EXPECT_EQ(errors, Errors{ hemera::ErrorCode::E4045 });
		EXPECT_EQ(*hemera::warning_list(), Warnings{});
		EXPECT_NE(scope.output.find("error hemera:W2001: Name mixes scripts."), std::string::npos) << scope.output;
	}
	{
		FrontEndFixture fixture;
		EXPECT_EQ(process_package(fixture, main, fake_std, { "hemera:*" }, { "*" }), Errors{});
		EXPECT_EQ(*hemera::warning_list(), Warnings{});
	}
}

// #allow hides a warning in its own declaration, in a function too, and nowhere else; one that isn't a pattern is an error
TEST(FrontEnd, AllowsWarningsInADeclaration)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	{
		FrontEndFixture fixture;
		hemera::ReportScope scope;
		hemera::set_report_scope(&scope);
		std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("allow_directive"), {}, {}, { "*" });
		hemera::set_report_scope(nullptr);
		EXPECT_EQ(errors, std::vector<hemera::ErrorCode>{ hemera::ErrorCode::E4045 }) << codes(errors) << scope.output;
		EXPECT_NE(scope.output.find("allow_directive.hsc(20,"), std::string::npos) << scope.output;
	}
	{
		FrontEndFixture fixture;
		std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("bad_allow_directive"));
		EXPECT_EQ(errors, (std::vector<hemera::ErrorCode>{ hemera::ErrorCode::E4046, hemera::ErrorCode::E4046,
			hemera::ErrorCode::E4046 })) << codes(errors);
	}
}

// ALLOWED_WARNINGS holds warnings with their prefixes, as string literals (E4046)
TEST(FrontEnd, ChecksAllowedWarnings)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("bad_allowed_warnings"));
	EXPECT_EQ(errors, std::vector<hemera::ErrorCode>{ hemera::ErrorCode::E4046 }) << codes(errors);

	std::vector<std::string> patterns;
	EXPECT_TRUE(hemera::add_warning_patterns(" hemera:W2001, fonts:*,* ", patterns));
	EXPECT_EQ(patterns, (std::vector<std::string>{ "hemera:W2001", "fonts:*", "*" }));
	for (const char* wrong : { "W2001", "hemera:E4015", "two words:W1", "hemera:", ":W1", "hemera:W-1" }) {
		EXPECT_FALSE(hemera::add_warning_patterns(wrong, patterns)) << wrong;
	}
	EXPECT_EQ(patterns.size(), 3u);
}

// hemera, the prefix of the compiler's own diagnostics, can't be a package's name (E4044)
TEST(FrontEnd, ReservesTheCompilersPrefix)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("hemera_package"));
	EXPECT_EQ(std::count(errors.begin(), errors.end(), hemera::ErrorCode::E4044), 1) << codes(errors);
}

/*
 * UTS #39's checks of a package's names outside ASCII: names that look like another, here or in another file (W2000),
 * a name mixing Latin and Cyrillic (W2001), and one in Runic (W2002); each once, and none for the names that are fine
 */
TEST(FrontEnd, WarnsOfNamesThatMislead)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("name_security"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	const std::vector<hemera::WarningCode>& warnings = *hemera::warning_list();
	EXPECT_EQ(std::count(warnings.begin(), warnings.end(), hemera::WarningCode::W2000), 2);
	EXPECT_EQ(std::count(warnings.begin(), warnings.end(), hemera::WarningCode::W2001), 1);
	EXPECT_EQ(std::count(warnings.begin(), warnings.end(), hemera::WarningCode::W2002), 1);
	EXPECT_EQ(warnings.size(), 4u);
}

/*
 * A generic argument the call's other arguments bind again is warned of (W4000): a typed value and a function's type do,
 * but an untyped literal doesn't, as it would bind only its default type, int for 0, where the call names u8.
 */
TEST(FrontEnd, WarnsOfRedundantGenericArguments)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("redundant_generics"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	const std::vector<hemera::WarningCode>& warnings = *hemera::warning_list();
	EXPECT_EQ(std::count(warnings.begin(), warnings.end(), hemera::WarningCode::W4000), 2);
	EXPECT_EQ(warnings.size(), 2u);
}

/*
 * An assignment whose right side calls something given &out, as a call on its left is, is warned of once (W4003): the
 * right side runs first. Written in order, given another variable, or with no call on the left, it isn't.
 */
TEST(FrontEnd, WarnsOfAssignmentOrder)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("assignment_order"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
	EXPECT_EQ(std::count(hemera::warning_list()->begin(), hemera::warning_list()->end(), hemera::WarningCode::W4003), 1);
}

/*
 * An untyped constant in a branch of an if or an arm of a match takes the type another branch gives, whichever comes
 * first; alone, the widest untyped constant's.
 */
TEST(FrontEnd, TypesBranchesTogether)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("branch_types"));

	EXPECT_TRUE(errors.empty()) << codes(errors);
}

// A place in the index as file:line:column, the file by its name alone, lines and columns from 1, for reading.
static std::string where(const hemera::IndexPlace& place) {
	std::ifstream file(place.file, std::ios::binary);
	const std::string text((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
	size_t line = 1;
	size_t line_start = 0;
	for (size_t i = 0; i < place.offset && i < text.size(); ++i) {
		if (text[i] == '\n') {
			++line;
			line_start = i + 1;
		}
	}
	const std::string name = std::filesystem::path(place.file).filename().string();
	return std::format("{}:{}:{}", name, line, place.offset - line_start + 1);
}

/*
 * The name index (docs/compilation.md, The Name Index): each use in the program's own code, of a declaration in
 * another package or file, a generic's instances, a field and a local, lands on where it's declared, and each
 * declaration has its kind, type and doc comment.
 */
TEST(FrontEnd, IndexesWhatNamesReferTo)
{
	hemera::disable_reporting_printing();
	StringCacheGuard string_cache;
	FrontEndFixture fixture;
	fixture.program_info->name_uses = std::make_shared<hemera::NameUses>();

	std::vector<hemera::ErrorCode> errors = process_package(fixture, scenario("name_index/main"));
	ASSERT_TRUE(errors.empty()) << reported(errors);
	hemera::NameIndex index;
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("name_index/main"));
	hemera::add_to_index(index, *fixture.program_info, options);

	std::set<std::string> uses;
	for (const auto& [use, target] : index.uses) {
		uses.insert(where(use) + " -> " + where(target));
	}
	for (const std::string& expected : {
		// A type and a function in another package, named through it
		"main.hsc:12:21 -> shapes.hsc:4:1",
		"main.hsc:13:19 -> shapes.hsc:17:1",
		// A constant, from this file and another
		"main.hsc:13:32 -> main.hsc:5:1",
		"helper.hsc:4:12 -> main.hsc:5:1",
		// A generic function, used through two instances, lands on the generic
		"main.hsc:14:14 -> main.hsc:7:1",
		"main.hsc:15:13 -> main.hsc:7:1",
		// A function in another file of the package
		"main.hsc:16:28 -> helper.hsc:3:1",
		// A field, through a local of its struct
		"main.hsc:16:16 -> shapes.hsc:6:5",
		// Locals
		"main.hsc:13:25 -> main.hsc:12:5",
		"main.hsc:16:12 -> main.hsc:13:5",
		"main.hsc:16:20 -> main.hsc:14:5",
		// A generic's parameter, in its body
		"main.hsc:8:12 -> main.hsc:7:16",
		}) {
		EXPECT_TRUE(uses.contains(expected)) << expected;
	}
	// Only names: a call keeps its value at its (, which isn't a use
	EXPECT_FALSE(uses.contains("main.hsc:14:19 -> main.hsc:7:1"));
	// Uses in the program's own code count, another package's included, but not in base, std or vendor
	EXPECT_TRUE(uses.contains("shapes.hsc:18:30 -> shapes.hsc:6:5"));
	for (const auto& [use, target] : index.uses) {
		EXPECT_FALSE(use.file.starts_with("<base>")) << use.file;
	}

	std::map<std::string, const hemera::IndexDeclaration*> declarations;
	for (const auto& [place, declaration] : index.declarations) {
		declarations[where(place)] = &declaration;
	}
	ASSERT_TRUE(declarations.contains("shapes.hsc:17:1"));
	const hemera::IndexDeclaration& moved = *declarations["shapes.hsc:17:1"];
	EXPECT_EQ("function", moved.kind);
	EXPECT_FALSE(moved.type.empty());
	EXPECT_EQ("The point moved.", moved.brief);
	ASSERT_EQ(3u, moved.tags.size());
	EXPECT_EQ("param", moved.tags[0].tag);
	EXPECT_EQ("point", moved.tags[0].name);
	ASSERT_TRUE(declarations.contains("shapes.hsc:4:1"));
	EXPECT_EQ("type", declarations["shapes.hsc:4:1"]->kind);
	EXPECT_EQ("A point on the plane.", declarations["shapes.hsc:4:1"]->brief);
	ASSERT_TRUE(declarations.contains("shapes.hsc:6:5"));
	EXPECT_EQ("field", declarations["shapes.hsc:6:5"]->kind);
	EXPECT_EQ("int", declarations["shapes.hsc:6:5"]->type);
	ASSERT_TRUE(declarations.contains("main.hsc:5:1"));
	EXPECT_EQ("constant", declarations["main.hsc:5:1"]->kind);
	ASSERT_TRUE(declarations.contains("main.hsc:14:5"));
	EXPECT_EQ("local", declarations["main.hsc:14:5"]->kind);
	EXPECT_EQ("int", declarations["main.hsc:14:5"]->type);
	// Every use's target is a declaration
	for (const auto& [use, target] : index.uses) {
		EXPECT_TRUE(index.declarations.contains(target)) << where(use) << " -> " << where(target);
	}

	// Every member is there, in its type, used or not, and each value says whose members follow a . after it
	const auto in_of = [&](const std::string& at) {
		const hemera::IndexDeclaration* declaration = declarations.contains(at) ? declarations[at] : nullptr;
		if (declaration == nullptr) {
			return std::string("missing");
		}
		return std::format("{} in {} of {}", declaration->kind, declaration->in.has_value() ? where(*declaration->in) : "-",
			declaration->of.has_value() ? where(*declaration->of) : "-");
	};
	EXPECT_EQ("field in shapes.hsc:4:1 of -", in_of("shapes.hsc:7:5"));
	EXPECT_EQ("member in shapes.hsc:22:1 of shapes.hsc:22:1", in_of("shapes.hsc:23:5"));
	EXPECT_EQ("member in shapes.hsc:22:1 of shapes.hsc:22:1", in_of("shapes.hsc:24:5"));
	EXPECT_EQ("variant in shapes.hsc:27:1 of -", in_of("shapes.hsc:28:5"));
	// A local of a struct, one a function gave, one through a pointer, and an enum's
	EXPECT_EQ("local in - of shapes.hsc:4:1", in_of("main.hsc:12:5"));
	EXPECT_EQ("local in - of shapes.hsc:4:1", in_of("main.hsc:13:5"));
	EXPECT_EQ("parameter in - of shapes.hsc:4:1", in_of("main.hsc:19:15"));
	EXPECT_EQ("local in - of shapes.hsc:22:1", in_of("main.hsc:20:5"));
	// A function, by its result
	EXPECT_EQ("function in - of shapes.hsc:4:1", in_of("shapes.hsc:17:1"));
	// A generic's parameter isn't typed, as its instances decide
	EXPECT_EQ("parameter in - of -", in_of("main.hsc:7:16"));

	// What a local can be: a parameter, a constant and a variable; only the variable can change
	const auto local_at = [&](const std::string& at) {
		const hemera::IndexDeclaration* declaration = declarations.contains(at) ? declarations[at] : nullptr;
		return declaration == nullptr ? std::string("missing")
			: std::format("{}{}", declaration->kind, declaration->readonly ? " readonly" : "");
	};
	EXPECT_EQ("parameter readonly", local_at("extras.hsc:12:15"));
	EXPECT_EQ("local readonly", local_at("extras.hsc:13:5"));
	EXPECT_EQ("local", local_at("extras.hsc:14:5"));
	// A type's shape, and a macro
	const auto shape_at = [&](const std::string& at) {
		return declarations.contains(at) ? declarations[at]->is : std::string("missing");
	};
	EXPECT_EQ("struct", shape_at("shapes.hsc:4:1"));
	EXPECT_EQ("enum", shape_at("shapes.hsc:22:1"));
	EXPECT_EQ("union", shape_at("shapes.hsc:27:1"));
	EXPECT_EQ("alias", shape_at("extras.hsc:19:1"));
	EXPECT_EQ("distinct", shape_at("extras.hsc:20:1"));
	ASSERT_TRUE(declarations.contains("extras.hsc:6:1"));
	EXPECT_TRUE(declarations["extras.hsc:6:1"]->macro);
	ASSERT_TRUE(declarations.contains("extras.hsc:12:1"));
	EXPECT_FALSE(declarations["extras.hsc:12:1"]->macro);
	// A function's parameters: names, types, a default where it's written, and a variadic one
	const auto parameters_at = [&](const std::string& at) {
		std::string found;
		if (!declarations.contains(at)) {
			return std::string("missing");
		}
		for (const hemera::IndexDeclaration::Parameter& parameter : declarations[at]->parameters) {
			found += std::format("{}{} : {}{}{}", found.empty() ? "" : ", ", parameter.name, parameter.type,
				parameter.default_span.has_value() ? std::format(" = [{}]", parameter.default_span->second - parameter.default_span->first) : "",
				parameter.variadic ? " ..." : "");
		}
		return found;
	};
	EXPECT_EQ("value : int, factor : int = [1], rest : int ...", parameters_at("extras.hsc:22:1"));
	// A generic's, as it's declared
	EXPECT_EQ("a : T, b : T", parameters_at("main.hsc:7:1"));
	EXPECT_EQ("by : int", parameters_at("extras.hsc:12:1"));
	EXPECT_EQ("", parameters_at("main.hsc:11:1"));
	// Functions declared in a function, generic or not, are functions with their parameters, whatever was indexed first
	EXPECT_EQ("function", local_at("extras.hsc:28:5"));
	EXPECT_EQ("x : T, y : T", parameters_at("extras.hsc:28:5"));
	EXPECT_EQ("function", local_at("extras.hsc:34:5"));
	EXPECT_EQ("x : int", parameters_at("extras.hsc:34:5"));
	EXPECT_TRUE(uses.contains("extras.hsc:37:20 -> extras.hsc:28:5"));
	EXPECT_TRUE(uses.contains("extras.hsc:37:12 -> extras.hsc:34:5"));

	// Each import, by the name it's used by: the folder of the package it names
	std::map<std::string, std::string> imports;
	for (const auto& [place, folder] : index.imports) {
		imports[where(place)] = folder;
	}
	ASSERT_EQ(2u, imports.size());
	ASSERT_TRUE(imports.contains("main.hsc:3:8"));
	EXPECT_TRUE(imports["main.hsc:3:8"].ends_with("/name_index/shapes")) << imports["main.hsc:3:8"];
	EXPECT_TRUE(imports.contains("extras.hsc:3:8"));
}
