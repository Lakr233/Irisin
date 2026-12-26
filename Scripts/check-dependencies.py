#!/usr/bin/env python3
"""Enforce Irisin's dependency, target, entitlement, daemon, and config boundaries.

Guards architectural invariants that the compiler alone does not check:
- Xcode target dependency boundaries (`irisind` -> IrisinProtocol only;
  `irisin-install` -> IrisinProtocol + IrisinInstaller + IrisinSystem only, and
  nothing else links IrisinSystem, which brings icli; `IrisinLaunchpad`
  -> no third-party UI libraries).
- Forbidden packages/products (`AlertController`, `LNPopupController`,
  `MachOKit`, `AuxiliaryExecute`, `SwiftMath`, `Runestone`, umbrella
  `Collections`).
- Swift 6 language mode (`SWIFT_VERSION = 6.0`) on every Xcode target.
- `IrisinDaemon/*.swift` imports system libraries and `IrisinProtocol` only.
- `Packages/IrisinExternalClient` and `Packages/IrisinWeb` have zero external
  package dependencies.
- Vendored `Packages/MarkdownView` stays stripped (no `.xcstrings`,
  `SwiftMath`, `MathRenderer*`, `CodeHighlighter*`, or `MarkdownView+SwiftUI`).
- `Packaging/irisind.entitlements` carries only its strict allowlist (no helper
  or LaunchServices/FrontBoard/icli entitlements).
- `com.apple.private.translation = true` lives in `irisin.entitlements` and
  `irisin-simulator.entitlements` only.
- `Packaging/wiki.qaq.irisind.plist` preserves `AbandonProcessGroup`,
  `DISABLE_TWEAKS`, `Umask`, and `UserName`.
- `Configuration/*.xcconfig` preserves required release and build invariants.
- No Swift file imports the umbrella `Collections` module (`import Collections`).
- `Irisin/` and `IrisinShared/`, which `IrisinKit` compiles too, reach a bundle
  through `HostEnvironment`: `Bundle.main` and a bare `UIImage(named:)` are
  another app's there. Each prominent bar button passes through
  `HostInterface.adopt(prominent:)`, or iOS 26 fills it with that app's tint.

Usage: check-dependencies.py <repository root>
"""

import plistlib
import re
import sys
from pathlib import Path

FORBIDDEN_PACKAGES = (
    "AlertController",
    "LNPopupController",
    "MachOKit",
    "AuxiliaryExecute",
    "SwiftMath",
    "Runestone",
)

LAUNCHPAD_FORBIDDEN_PRODUCTS = {
    "SnapKit",
    "Then",
    "SPIndicator",
    "SDWebImage",
    "OrderedCollections",
    "Collections",
    "Litext",
    "LitextAnimation",
    "PackageDepiction",
    "MarkdownView",
    "MarkdownParser",
    "Runestone",
    "ArgumentParser",
}

LAUNCHPAD_ALLOWED_REMOTE_PACKAGES = {"Dog"}

DAEMON_ALLOWED_IMPORTS = {
    "CoreFoundation",
    "Darwin",
    "Dispatch",
    "Foundation",
    "IrisinProtocol",
    "MachO",
    "Security",
    "System",
    "XPC",
    "os",
}

DAEMON_ENTITLEMENTS_ALLOWLIST = {
    "com.apple.private.security.no-sandbox": True,
    "com.apple.private.security.storage.AppBundles": True,
    "com.apple.private.security.storage.AppDataContainers": True,
    "platform-application": True,
}

TRANSLATION_REQUIRED_ENTITLEMENTS = (
    "irisin.entitlements",
    "irisin-simulator.entitlements",
)

TRANSLATION_FORBIDDEN_ENTITLEMENTS = (
    "irisin-launchpad.entitlements",
    "irisin-cli.entitlements",
    "irisind.entitlements",
    "irisin-install.entitlements",
)

# Files that mean the process's own bundle: what the framework does not
# compile, and what asks about the app itself (its icon, its usage strings,
# its registration, the bootstrap it was installed by).
MAIN_BUNDLE_FILES = {
    "Irisin/main.swift",
    "Irisin/Extension/UIViewController+Alert.swift",
    "Irisin/Services/Privilege/OperationConfirmation.swift",
    "IrisinShared/Application/AppEnvironment.swift",
    "IrisinShared/Application/AppPaths.swift",
    "IrisinShared/Application/HostEnvironment.swift",
    "IrisinShared/Services/Common/CellularPolicy.swift",
    "IrisinShared/Services/Common/JailbreakRoot.swift",
    "IrisinShared/Services/Common/PackagedArchitecture.swift",
    "IrisinShared/Services/PackageQueue/PackageQueue.swift",
    "IrisinShared/Services/Privilege/OwnRegistration.swift",
    "IrisinShared/Services/WebManagement/WebCalls.swift",
    "IrisinShared/Services/WebManagement/WebManagement.swift",
}

SWIFT_SOURCE_ROOTS = (
    "Irisin",
    "IrisinShared",
    "IrisinFramework",
    "IrisinKitExampleApp",
    "IrisinLaunchpad",
    "IrisinDaemon",
    "IrisinInstall",
    "IrisinCLI",
    "Packages",
)

IMPORT_RE = re.compile(
    r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*import\s+"
    r"(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?"
    r"([A-Za-z_][A-Za-z0-9_]*)"
)


def strip_swift_comments(text: str) -> str:
    """Remove // and /* ... */ comments while keeping line count intact."""
    text = re.sub(r"/\*.*?\*/", lambda m: "\n" * m.group(0).count("\n"), text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def section_text(pbxproj: str, section: str) -> str:
    pattern = re.compile(
        rf"/\* Begin {re.escape(section)} section \*/(.*?)/\* End {re.escape(section)} section \*/",
        re.S,
    )
    match = pattern.search(pbxproj)
    return match.group(1) if match else ""


def parse_pbxproj_blocks(section: str) -> dict[str, str]:
    """Parse top-level `<ID> /* ... */ = { ... };` entries inside a pbxproj section."""
    blocks: dict[str, str] = {}
    entry_re = re.compile(r"^\t\t([0-9A-F]{24})(?:\s*/\*.*?\*/)?\s*=\s*\{", re.M)
    for match in entry_re.finditer(section):
        obj_id = match.group(1)
        depth = 1
        pos = match.end()
        while pos < len(section) and depth > 0:
            ch = section[pos]
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
            pos += 1
        blocks[obj_id] = section[match.end() : pos - 1]
    return blocks


def extract_pbx_scalar(body: str, key: str) -> str | None:
    match = re.search(rf"\b{re.escape(key)}\s*=\s*(?:\"([^\"]*)\"|([^;\s]+))\s*;", body)
    if not match:
        return None
    return match.group(1) if match.group(1) is not None else match.group(2)


def extract_pbx_list_ids(body: str, key: str) -> list[str]:
    match = re.search(rf"\b{re.escape(key)}\s*=\s*\((.*?)\);", body, re.S)
    if not match:
        return []
    return re.findall(r"\b([0-9A-F]{24})\b", match.group(1))


def check_pbxproj(root: Path) -> list[str]:
    errors: list[str] = []
    pbx_path = root / "Irisin.xcodeproj" / "project.pbxproj"
    text = pbx_path.read_text(encoding="utf-8")

    # Parse remote packages
    remote_blocks = parse_pbxproj_blocks(section_text(text, "XCRemoteSwiftPackageReference"))
    remote_packages: dict[str, tuple[str, str]] = {}
    for obj_id, body in remote_blocks.items():
        url = extract_pbx_scalar(body, "repositoryURL") or ""
        name = url.rstrip("/").rsplit("/", 1)[-1].removesuffix(".git")
        remote_packages[obj_id] = (name, url)

    # Parse product dependencies
    product_blocks = parse_pbxproj_blocks(section_text(text, "XCSwiftPackageProductDependency"))
    products: dict[str, tuple[str, str | None]] = {}
    for obj_id, body in product_blocks.items():
        product_name = extract_pbx_scalar(body, "productName") or ""
        pkg_match = re.search(r"\bpackage\s*=\s*([0-9A-F]{24})\b", body)
        pkg_id = pkg_match.group(1) if pkg_match else None
        products[obj_id] = (product_name, pkg_id)
        if product_name == "Collections":
            errors.append(
                "Irisin.xcodeproj/project.pbxproj: umbrella product 'Collections' is forbidden; "
                "link the narrowest module (e.g. OrderedCollections)"
            )
        for forbidden in FORBIDDEN_PACKAGES:
            if product_name == forbidden or product_name.startswith(forbidden):
                errors.append(f"Irisin.xcodeproj/project.pbxproj: forbidden product '{product_name}'")

    # Check forbidden packages in remote/local references
    for _, (name, url) in remote_packages.items():
        for forbidden in FORBIDDEN_PACKAGES:
            if forbidden.lower() in name.lower() or forbidden.lower() in url.lower():
                errors.append(f"Irisin.xcodeproj/project.pbxproj: forbidden remote package '{url}'")

    local_blocks = parse_pbxproj_blocks(section_text(text, "XCLocalSwiftPackageReference"))
    for _, body in local_blocks.items():
        rel = extract_pbx_scalar(body, "relativePath") or ""
        for forbidden in FORBIDDEN_PACKAGES:
            if forbidden.lower() in rel.lower():
                errors.append(f"Irisin.xcodeproj/project.pbxproj: forbidden local package '{rel}'")

    # Parse build configurations & configuration lists
    cfg_blocks = parse_pbxproj_blocks(section_text(text, "XCBuildConfiguration"))
    cfg_lists = parse_pbxproj_blocks(section_text(text, "XCConfigurationList"))

    for obj_id, body in cfg_blocks.items():
        swift_ver = extract_pbx_scalar(body, "SWIFT_VERSION")
        if swift_ver is not None and swift_ver != "6.0":
            cfg_name = extract_pbx_scalar(body, "name") or obj_id
            errors.append(
                f"Irisin.xcodeproj/project.pbxproj: configuration {obj_id} ({cfg_name}) "
                f"sets SWIFT_VERSION = {swift_ver}, expected 6.0"
            )

    # Parse native targets
    target_blocks = parse_pbxproj_blocks(section_text(text, "PBXNativeTarget"))
    seen_targets: set[str] = set()
    for _, body in target_blocks.items():
        target_name = extract_pbx_scalar(body, "name") or ""
        seen_targets.add(target_name)
        dep_ids = extract_pbx_list_ids(body, "packageProductDependencies")
        dep_products = [products[dep_id][0] for dep_id in dep_ids if dep_id in products]

        if target_name == "irisind":
            if set(dep_products) != {"IrisinProtocol"}:
                errors.append(
                    f"Irisin.xcodeproj/project.pbxproj: target 'irisind' must link IrisinProtocol only, "
                    f"got {sorted(dep_products)}"
                )
        elif target_name == "irisin-install":
            if set(dep_products) != {"IrisinProtocol", "IrisinInstaller", "IrisinSystem"}:
                errors.append(
                    f"Irisin.xcodeproj/project.pbxproj: target 'irisin-install' must link "
                    f"IrisinProtocol, IrisinInstaller and IrisinSystem only, got {sorted(dep_products)}"
                )
        elif target_name == "IrisinLaunchpad":
            for dep_id in dep_ids:
                if dep_id not in products:
                    continue
                prod_name, pkg_id = products[dep_id]
                if prod_name in LAUNCHPAD_FORBIDDEN_PRODUCTS:
                    errors.append(
                        f"Irisin.xcodeproj/project.pbxproj: target 'IrisinLaunchpad' must not link "
                        f"UI/third-party product '{prod_name}'"
                    )
                if pkg_id is not None:
                    remote_name = remote_packages.get(pkg_id, (pkg_id, ""))[0]
                    if remote_name not in LAUNCHPAD_ALLOWED_REMOTE_PACKAGES:
                        errors.append(
                            f"Irisin.xcodeproj/project.pbxproj: target 'IrisinLaunchpad' links "
                            f"disallowed remote package '{remote_name}' ({prod_name})"
                        )

        # icli is private API for a root helper: no app, and no framework
        # another app embeds, may link it
        if target_name != "irisin-install" and "IrisinSystem" in dep_products:
            errors.append(
                f"Irisin.xcodeproj/project.pbxproj: target '{target_name}' must not link IrisinSystem"
            )

        # Verify every build config of every native target sets SWIFT_VERSION = 6.0
        cfg_list_match = re.search(r"\bbuildConfigurationList\s*=\s*([0-9A-F]{24})\b", body)
        if cfg_list_match and cfg_list_match.group(1) in cfg_lists:
            list_body = cfg_lists[cfg_list_match.group(1)]
            for cfg_id in extract_pbx_list_ids(list_body, "buildConfigurations"):
                cfg_body = cfg_blocks.get(cfg_id, "")
                cfg_name = extract_pbx_scalar(cfg_body, "name") or cfg_id
                swift_ver = extract_pbx_scalar(cfg_body, "SWIFT_VERSION")
                if swift_ver != "6.0":
                    errors.append(
                        f"Irisin.xcodeproj/project.pbxproj: target '{target_name}' ({cfg_name}) "
                        f"has SWIFT_VERSION = {swift_ver!r}, expected '6.0'"
                    )

    for required in ("irisind", "irisin-install", "IrisinLaunchpad", "Irisin", "IrisinKit"):
        if required not in seen_targets:
            errors.append(f"Irisin.xcodeproj/project.pbxproj: expected target '{required}' not found")

    return errors


def check_package_manifests(root: Path) -> list[str]:
    errors: list[str] = []
    packages_dir = root / "Packages"
    for manifest in sorted(packages_dir.glob("*/Package.swift")):
        rel = manifest.relative_to(root)
        stripped = strip_swift_comments(manifest.read_text(encoding="utf-8"))
        for forbidden in FORBIDDEN_PACKAGES:
            if re.search(rf"\b{re.escape(forbidden)}\b", stripped):
                errors.append(f"{rel}: references forbidden dependency '{forbidden}'")
        if re.search(r'\.product\(\s*name:\s*"Collections"\b', stripped):
            errors.append(f"{rel}: links umbrella 'Collections' product; use OrderedCollections")

    # Zero external dependencies in IrisinExternalClient and IrisinWeb
    for pkg_name in ("IrisinExternalClient", "IrisinWeb"):
        manifest = packages_dir / pkg_name / "Package.swift"
        rel = manifest.relative_to(root)
        if not manifest.is_file():
            errors.append(f"{rel}: missing manifest")
            continue
        stripped = strip_swift_comments(manifest.read_text(encoding="utf-8"))
        if ".package(" in stripped:
            errors.append(f"{rel}: must have zero external package dependencies")

    return errors


def check_daemon_imports(root: Path) -> list[str]:
    errors: list[str] = []
    daemon_dir = root / "IrisinDaemon"
    for path in sorted(daemon_dir.rglob("*.swift")):
        rel = path.relative_to(root)
        stripped = strip_swift_comments(path.read_text(encoding="utf-8"))
        for lineno, line in enumerate(stripped.splitlines(), start=1):
            match = IMPORT_RE.match(line)
            if not match:
                continue
            module = match.group(1)
            if module not in DAEMON_ALLOWED_IMPORTS:
                errors.append(
                    f"{rel}:{lineno}: IrisinDaemon may only import system libraries and IrisinProtocol, "
                    f"not '{module}'"
                )
    return errors


def check_markdownview(root: Path) -> list[str]:
    errors: list[str] = []
    mv_dir = root / "Packages" / "MarkdownView"
    if not mv_dir.is_dir():
        return [f"Packages/MarkdownView: missing directory"]

    for path in sorted(mv_dir.rglob("*")):
        rel_parts = path.relative_to(mv_dir).parts
        if ".build" in rel_parts or ".swiftpm" in rel_parts:
            continue
        name = path.name
        rel = path.relative_to(root)
        if name.endswith(".xcstrings"):
            errors.append(f"{rel}: MarkdownView must not ship string catalogs")
        if name.startswith("MathRenderer"):
            errors.append(f"{rel}: MarkdownView must not include MathRenderer")
        if name.startswith("CodeHighlighter"):
            errors.append(f"{rel}: MarkdownView must not include CodeHighlighter")
        if name == "MarkdownView+SwiftUI" or "MarkdownView+SwiftUI" in rel_parts:
            errors.append(f"{rel}: MarkdownView must not include SwiftUI wrapper")
        if "SwiftMath" in name:
            errors.append(f"{rel}: MarkdownView must not include SwiftMath")

    for path in sorted(mv_dir.rglob("*.swift")):
        if ".build" in path.parts:
            continue
        stripped = strip_swift_comments(path.read_text(encoding="utf-8"))
        if re.search(r"\bSwiftMath\b", stripped):
            errors.append(f"{path.relative_to(root)}: references SwiftMath")

    return errors


def check_entitlements_and_launchd(root: Path) -> list[str]:
    errors: list[str] = []
    packaging = root / "Packaging"

    # irisind.entitlements strict allowlist
    daemon_ent_path = packaging / "irisind.entitlements"
    daemon_ent = plistlib.loads(daemon_ent_path.read_bytes())
    extra_keys = sorted(set(daemon_ent) - set(DAEMON_ENTITLEMENTS_ALLOWLIST))
    missing_keys = sorted(set(DAEMON_ENTITLEMENTS_ALLOWLIST) - set(daemon_ent))
    for key in extra_keys:
        errors.append(f"Packaging/irisind.entitlements: disallowed key '{key}' (helper/privileged key belongs in irisin-install only)")
    for key in missing_keys:
        errors.append(f"Packaging/irisind.entitlements: missing required key '{key}'")
    for key, expected in DAEMON_ENTITLEMENTS_ALLOWLIST.items():
        if key in daemon_ent and daemon_ent[key] is not expected:
            errors.append(f"Packaging/irisind.entitlements: '{key}' is {daemon_ent[key]!r}, expected {expected!r}")

    # com.apple.private.translation presence/absence
    translation_key = "com.apple.private.translation"
    for name in TRANSLATION_REQUIRED_ENTITLEMENTS:
        path = packaging / name
        data = plistlib.loads(path.read_bytes())
        if data.get(translation_key) is not True:
            errors.append(f"Packaging/{name}: must set {translation_key} = true")
    for name in TRANSLATION_FORBIDDEN_ENTITLEMENTS:
        path = packaging / name
        data = plistlib.loads(path.read_bytes())
        if translation_key in data:
            errors.append(f"Packaging/{name}: must not carry {translation_key}")

    # wiki.qaq.irisind.plist invariants
    daemon_plist_path = packaging / "wiki.qaq.irisind.plist"
    daemon_plist = plistlib.loads(daemon_plist_path.read_bytes())
    if daemon_plist.get("AbandonProcessGroup") is not True:
        errors.append("Packaging/wiki.qaq.irisind.plist: AbandonProcessGroup must be true")
    env = daemon_plist.get("EnvironmentVariables")
    if not isinstance(env, dict) or env.get("DISABLE_TWEAKS") != "1":
        errors.append("Packaging/wiki.qaq.irisind.plist: EnvironmentVariables.DISABLE_TWEAKS must be '1'")
    if daemon_plist.get("Umask") != 18 or isinstance(daemon_plist.get("Umask"), bool):
        errors.append("Packaging/wiki.qaq.irisind.plist: Umask must be integer 18 (0022)")
    if daemon_plist.get("UserName") != "root":
        errors.append("Packaging/wiki.qaq.irisind.plist: UserName must be 'root'")

    return errors


def check_xcconfigs(root: Path) -> list[str]:
    errors: list[str] = []
    config_dir = root / "Configuration"
    expected = {
        "Base.xcconfig": (
            ("PLIST_FILE_OUTPUT_FORMAT", "same-as-input"),
            ("SWIFT_UPCOMING_FEATURE_CONCISE_MAGIC_FILE", "YES"),
        ),
        "Release.xcconfig": (
            ("ENABLE_CODE_COVERAGE", "NO"),
            ("LD_EXPORT_SYMBOLS", "NO"),
        ),
        "Size.xcconfig": (
            ("SWIFT_OPTIMIZATION_LEVEL", "-Osize"),
            ("GCC_OPTIMIZATION_LEVEL", "z"),
        ),
    }
    for filename, pairs in expected.items():
        path = config_dir / filename
        if not path.is_file():
            errors.append(f"Configuration/{filename}: missing file")
            continue
        lines = path.read_text(encoding="utf-8").splitlines()
        settings: dict[str, str] = {}
        for line in lines:
            clean = line.split("//", 1)[0].strip()
            if "=" in clean:
                k, v = clean.split("=", 1)
                settings[k.strip()] = v.strip()
        for key, wanted in pairs:
            actual = settings.get(key)
            if actual != wanted:
                errors.append(
                    f"Configuration/{filename}: expected '{key} = {wanted}', got {actual!r}"
                )
    return errors


def check_no_umbrella_collections_import(root: Path) -> list[str]:
    errors: list[str] = []
    pattern = re.compile(r"^import Collections\s*$")
    cryptokit_symbol_re = re.compile(
        r"\b(CryptoKit|SHA256|SHA384|SHA512|Insecure|HMAC|HKDF|SymmetricKey|ChaChaPoly|AES|Curve25519|P256|P384|P521|Digest)\b"
    )
    for folder in SWIFT_SOURCE_ROOTS:
        base = root / folder
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*.swift")):
            if ".build" in path.parts:
                continue
            raw = path.read_text(encoding="utf-8", errors="replace")
            stripped = strip_swift_comments(raw)
            seen_imports: set[str] = set()
            has_cryptokit_import = False
            for lineno, line in enumerate(stripped.splitlines(), start=1):
                if pattern.match(line):
                    errors.append(
                        f"{path.relative_to(root)}:{lineno}: do not import umbrella 'Collections'; "
                        "import the specific module (e.g. OrderedCollections)"
                    )
                imp = IMPORT_RE.match(line)
                if imp:
                    mod = imp.group(1)
                    if mod in FORBIDDEN_PACKAGES:
                        errors.append(
                            f"{path.relative_to(root)}:{lineno}: forbidden module '{mod}'"
                        )
                    if mod in seen_imports and not re.search(r"#if\b", stripped):
                        errors.append(
                            f"{path.relative_to(root)}:{lineno}: duplicate import '{mod}'"
                        )
                    seen_imports.add(mod)
                    if mod == "CryptoKit":
                        has_cryptokit_import = True
            if has_cryptokit_import:
                body_without_imports = "\n".join(
                    l for l in stripped.splitlines() if not IMPORT_RE.match(l)
                )
                if not cryptokit_symbol_re.search(body_without_imports):
                    errors.append(
                        f"{path.relative_to(root)}: unused 'import CryptoKit'"
                    )
    return errors


def check_resolver_no_subscript_force_unwrap(root: Path) -> list[str]:
    """Guard against recurring subscript force-unwraps (`ids[index]!`) in AptResolver."""
    errors: list[str] = []
    resolver_dir = root / "Packages" / "AptRepository" / "Sources" / "AptResolver"
    if not resolver_dir.is_dir():
        return errors
    pattern = re.compile(r"\[[^\]\n]+\]!")
    for path in sorted(resolver_dir.rglob("*.swift")):
        stripped = strip_swift_comments(path.read_text(encoding="utf-8", errors="replace"))
        for lineno, line in enumerate(stripped.splitlines(), start=1):
            if pattern.search(line):
                errors.append(
                    f"{path.relative_to(root)}:{lineno}: avoid subscript force-unwrap in AptResolver; unwrap safely"
                )
    return errors


def check_no_dangling_doc_refs(root: Path) -> list[str]:
    """Every Documentation/<Name>.md path cited in tracked build/code files must exist."""
    errors: list[str] = []
    doc_ref_re = re.compile(r"Documentation/[A-Za-z0-9_.-]+\.md")
    scan_paths: list[Path] = [root / "Makefile"]
    for rel in (".github/workflows", "Scripts", "Irisin", "IrisinShared", "IrisinLaunchpad", "IrisinDaemon", "IrisinInstall", "IrisinCLI", "Packages"):
        p = root / rel
        if p.is_dir():
            for child in sorted(p.rglob("*")):
                if ".build" in child.parts or not child.is_file():
                    continue
                if child.suffix in (".swift", ".py", ".sh", ".yml", ".yaml", ".txt", ".md"):
                    scan_paths.append(child)
    for path in scan_paths:
        if not path.is_file() or path.name == "check-dependencies.py":
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        for lineno, line in enumerate(text.splitlines(), start=1):
            for match in doc_ref_re.finditer(line):
                ref = match.group(0)
                if not (root / ref).exists():
                    errors.append(
                        f"{path.relative_to(root)}:{lineno}: dangling doc reference '{ref}'"
                    )
    return errors


def check_embeddable_sources(root: Path) -> list[str]:
    errors: list[str] = []
    for directory in ("Irisin", "IrisinShared"):
        for path in sorted((root / directory).rglob("*.swift")):
            rel = path.relative_to(root).as_posix()
            if rel in MAIN_BUNDLE_FILES:
                continue
            stripped = strip_swift_comments(path.read_text(encoding="utf-8"))
            for lineno, line in enumerate(stripped.splitlines(), start=1):
                if "Bundle.main" in line:
                    errors.append(f"{rel}:{lineno}: Bundle.main is another app's inside IrisinKit; use HostEnvironment.resources")
                if re.search(r"UIImage\(named: \"[^\"]*\"\)", line):
                    errors.append(f"{rel}:{lineno}: UIImage(named:) looks in the main bundle; add `in: HostEnvironment.resources`")
            prominent = len(re.findall(r"\bstyle(?:: | = )\.(?:done|prominent)\b|ystemItem: \.done\b", stripped))
            adopted = stripped.count("HostInterface.adopt(prominent:")
            if prominent != adopted:
                errors.append(
                    f"{rel}: {prominent} prominent bar button(s) and {adopted} HostInterface.adopt(prominent:) call(s); "
                    "each needs its own, or it takes another app's tint inside IrisinKit"
                )
    return errors


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("usage: check-dependencies.py <repository root>", file=sys.stderr)
        return 64
    root = Path(argv[1]).resolve()
    errors = (
        check_pbxproj(root)
        + check_package_manifests(root)
        + check_daemon_imports(root)
        + check_markdownview(root)
        + check_entitlements_and_launchd(root)
        + check_xcconfigs(root)
        + check_no_umbrella_collections_import(root)
        + check_resolver_no_subscript_force_unwrap(root)
        + check_no_dangling_doc_refs(root)
        + check_embeddable_sources(root)
    )
    for err in errors:
        print(f"error: {err}", file=sys.stderr)
    if errors:
        print(f"error: {len(errors)} dependency/boundary violation(s)", file=sys.stderr)
        return 65
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
