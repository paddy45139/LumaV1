"""Generates ios/Luma.xcodeproj (objectVersion 77, folder-synchronized groups; Xcode 16+)."""
import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "ios"


def oid(name: str) -> str:
    return hashlib.md5(name.encode()).hexdigest()[:24].upper()


def settings(d: dict) -> str:
    def fmt(v):
        if isinstance(v, list):
            return "(" + "".join(f'"{x}", ' for x in v) + ")"
        return f'"{v}"'
    return "{\n" + "".join(f"\t\t\t\t{k} = {fmt(v)};\n" for k, v in sorted(d.items())) + "\t\t\t}"


common = {
    "ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES",
    "IPHONEOS_DEPLOYMENT_TARGET": "17.0", "SDKROOT": "iphoneos", "SWIFT_VERSION": "5.0", "TARGETED_DEVICE_FAMILY": "1",
    "ENABLE_USER_SCRIPT_SANDBOXING": "YES", "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES",
}
proj_debug = {**common, "DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0",
              "ONLY_ACTIVE_ARCH": "YES", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)", "SWIFT_OPTIMIZATION_LEVEL": "-Onone"}
proj_release = {**common, "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "SWIFT_COMPILATION_MODE": "wholemodule", "VALIDATE_PRODUCT": "YES"}
app = {
    "PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": "de.luma.app", "INFOPLIST_FILE": "Config/Luma-Info.plist",
    "GENERATE_INFOPLIST_FILE": "YES", "INFOPLIST_KEY_CFBundleDisplayName": "Luma",
    "INFOPLIST_KEY_NSCameraUsageDescription": "Luma nutzt die Kamera, um Mahlzeiten und Barcodes zu erfassen.",
    "INFOPLIST_KEY_NSMicrophoneUsageDescription": "Luma nutzt das Mikrofon, damit du Mahlzeiten einsprechen kannst. Audio wird nicht gespeichert.",
    "INFOPLIST_KEY_NSSpeechRecognitionUsageDescription": "Luma erkennt deine Sprache auf dem iPhone, um Mahlzeiten zu erfassen.",
    "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": "YES", "INFOPLIST_KEY_UILaunchScreen_Generation": "YES",
    "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone": "UIInterfaceOrientationPortrait",
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_STYLE": "Automatic", "CURRENT_PROJECT_VERSION": "1", "MARKETING_VERSION": "1.0", "ENABLE_PREVIEWS": "YES",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"], "SWIFT_EMIT_LOC_STRINGS": "YES",
}
unit = {"PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": "de.luma.app.tests", "GENERATE_INFOPLIST_FILE": "YES",
        "BUNDLE_LOADER": "$(TEST_HOST)", "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/Luma.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Luma", "CODE_SIGN_STYLE": "Automatic"}
ui = {"PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": "de.luma.app.uitests", "GENERATE_INFOPLIST_FILE": "YES",
      "TEST_TARGET_NAME": "Luma", "CODE_SIGN_STYLE": "Automatic"}

targets = [
    ("Luma", "com.apple.product-type.application", "Luma.app", "wrapper.application", app, {"LUMA_MODE": "demo"}, {"LUMA_MODE": "live"}),
    ("LumaTests", "com.apple.product-type.bundle.unit-test", "LumaTests.xctest", "wrapper.cfbundle", unit, {}, {}),
    ("LumaUITests", "com.apple.product-type.bundle.ui-testing", "LumaUITests.xctest", "wrapper.cfbundle", ui, {}, {}),
]

o = []
P = oid("project"); MAIN = oid("maingroup"); PRODUCTS = oid("products"); CONFIG = oid("configgroup"); XCCONFIG = oid("xcconfig")
PKG = oid("pkg"); PKGDEP = oid("pkgdep"); PKGBUILD = oid("pkgbuild")

o.append(f'\t\t{XCCONFIG} = {{isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Luma.xcconfig; sourceTree = "<group>"; }};')
o.append(f'\t\t{oid("plistref")} = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = "Luma-Info.plist"; sourceTree = "<group>"; }};')
o.append(f'\t\t{PKGBUILD} = {{isa = PBXBuildFile; productRef = {PKGDEP}; }};')
for name, _, product, ftype, *_ in targets:
    o.append(f'\t\t{oid(name + "product")} = {{isa = PBXFileReference; explicitFileType = {ftype}; includeInIndex = 0; path = {product}; sourceTree = BUILT_PRODUCTS_DIR; }};')
    o.append(f'\t\t{oid(name + "sync")} = {{isa = PBXFileSystemSynchronizedRootGroup; path = {name}; sourceTree = "<group>"; }};')
o.append(f'\t\t{MAIN} = {{isa = PBXGroup; children = ({"".join(oid(t[0] + "sync") + ", " for t in targets)}{CONFIG}, {PRODUCTS}, ); sourceTree = "<group>"; }};')
o.append(f'\t\t{CONFIG} = {{isa = PBXGroup; children = ({XCCONFIG}, {oid("plistref")}, ); path = Config; sourceTree = "<group>"; }};')
o.append(f'\t\t{PRODUCTS} = {{isa = PBXGroup; children = ({"".join(oid(t[0] + "product") + ", " for t in targets)}); name = Products; sourceTree = "<group>"; }};')

lists = []
for name, ptype, product, _, base, dbg, rel in targets:
    T = oid(name)
    phases = [oid(name + "sources"), oid(name + "frameworks"), oid(name + "resources")]
    files = f"{PKGBUILD}, " if name == "Luma" else ""
    o.append(f'\t\t{phases[0]} = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};')
    o.append(f'\t\t{phases[1]} = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({files}); runOnlyForDeploymentPostprocessing = 0; }};')
    o.append(f'\t\t{phases[2]} = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};')
    deps = ""
    if name != "Luma":
        proxy, dep = oid(name + "proxy"), oid(name + "dep")
        o.append(f'\t\t{proxy} = {{isa = PBXContainerItemProxy; containerPortal = {P}; proxyType = 1; remoteGlobalIDString = {oid("Luma")}; remoteInfo = Luma; }};')
        o.append(f'\t\t{dep} = {{isa = PBXTargetDependency; target = {oid("Luma")}; targetProxy = {proxy}; }};')
        deps = f"{dep}, "
    cl, cd, cr = oid(name + "cl"), oid(name + "cd"), oid(name + "cr")
    xc = f"baseConfigurationReference = {XCCONFIG}; " if name == "Luma" else ""
    o.append(f'\t\t{cd} = {{isa = XCBuildConfiguration; {xc}buildSettings = {settings({**base, **dbg})}; name = Debug; }};')
    o.append(f'\t\t{cr} = {{isa = XCBuildConfiguration; {xc}buildSettings = {settings({**base, **rel})}; name = Release; }};')
    lists.append(f'\t\t{cl} = {{isa = XCConfigurationList; buildConfigurations = ({cd}, {cr}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};')
    # LumaTests only needs the module for `import LumaCore`; symbols come from the host app via BUNDLE_LOADER.
    pkgs = f"packageProductDependencies = ({PKGDEP}, ); " if name in ("Luma", "LumaTests") else ""
    o.append(f'\t\t{T} = {{isa = PBXNativeTarget; buildConfigurationList = {cl}; buildPhases = ({", ".join(phases)}, ); buildRules = (); dependencies = ({deps}); '
             f'fileSystemSynchronizedGroups = ({oid(name + "sync")}, ); name = {name}; {pkgs}productName = {name}; productReference = {oid(name + "product")}; productType = "{ptype}"; }};')

pd, pr, pl = oid("projdebug"), oid("projrelease"), oid("projlist")
o.append(f'\t\t{pd} = {{isa = XCBuildConfiguration; buildSettings = {settings(proj_debug)}; name = Debug; }};')
o.append(f'\t\t{pr} = {{isa = XCBuildConfiguration; buildSettings = {settings(proj_release)}; name = Release; }};')
lists.append(f'\t\t{pl} = {{isa = XCConfigurationList; buildConfigurations = ({pd}, {pr}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};')
o += lists
o.append(f'\t\t{PKG} = {{isa = XCLocalSwiftPackageReference; relativePath = LumaCore; }};')
o.append(f'\t\t{PKGDEP} = {{isa = XCSwiftPackageProductDependency; package = {PKG}; productName = LumaCore; }};')
o.append(f'\t\t{P} = {{isa = PBXProject; attributes = {{BuildIndependentTargetsInParallel = 1; LastSwiftUpdateCheck = 1600; LastUpgradeCheck = 1600; }}; '
         f'buildConfigurationList = {pl}; developmentRegion = de; hasScannedForEncodings = 0; knownRegions = (de, en, Base, ); mainGroup = {MAIN}; '
         f'minimizedProjectReferenceProxies = 1; packageReferences = ({PKG}, ); preferredProjectObjectVersion = 77; productRefGroup = {PRODUCTS}; '
         f'projectDirPath = ""; projectRoot = ""; targets = ({"".join(oid(t[0]) + ", " for t in targets)}); }};')

pbx = "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 77;\n\tobjects = {\n" + "\n".join(o) + f"\n\t}};\n\trootObject = {P};\n}}\n"
proj = ROOT / "Luma.xcodeproj"
(proj / "xcshareddata" / "xcschemes").mkdir(parents=True, exist_ok=True)
(proj / "project.pbxproj").write_text(pbx)


def ref(name, product):
    return (f'<BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{oid(name)}" BuildableName = "{product}" '
            f'BlueprintName = "{name}" ReferencedContainer = "container:Luma.xcodeproj"></BuildableReference>')


scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            {ref("Luma", "Luma.app")}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference skipped = "NO">{ref("LumaTests", "LumaTests.xctest")}</TestableReference>
         <TestableReference skipped = "NO">{ref("LumaUITests", "LumaUITests.xctest")}</TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">{ref("Luma", "Luma.app")}</BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">{ref("Luma", "Luma.app")}</BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"></AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"></ArchiveAction>
</Scheme>
'''
(proj / "xcshareddata" / "xcschemes" / "Luma.xcscheme").write_text(scheme)
print("ok", len(o), "objects")
