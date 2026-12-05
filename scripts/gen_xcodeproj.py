#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
gen_xcodeproj.py — 生成 BPPlayer.xcodeproj/project.pbxproj

手写 pbxproj 的 UUID 极易出错，这里用脚本按固定规则生成，可重复、可 diff。
用法： python3 scripts/gen_xcodeproj.py
"""

import os
import hashlib
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP_NAME = "BPPlayer"
BUNDLE_ID = "com.mosenwoek.bpplayer"
DEPLOY_TARGET = "17.0"
SWIFT_VERSION = "5.0"
TEAM_ID = ""   # 留空，在 Xcode 里选 Team 或构建设 DEVELOPMENT_TEAM=xxx


def uid(*parts: str) -> str:
    """24 位大写十六进制，稳定可复现。"""
    h = hashlib.sha1("|".join(parts).encode()).hexdigest()
    return h[:24].upper()


def collect_sources() -> list[str]:
    src_root = ROOT / APP_NAME
    files = []
    for p in sorted(src_root.rglob("*.swift")):
        files.append(str(p.relative_to(ROOT)))
    return files


def collect_metal() -> list[str]:
    """Metal shader 要单独编译进 default.metallib，不能当普通资源。"""
    src_root = ROOT / APP_NAME
    return [str(p.relative_to(ROOT)) for p in sorted(src_root.rglob("*.metal"))]


def collect_resources() -> list[str]:
    """非代码资源目录：AndroidAssets（图标/词典/shader 源文件）与 Assets.xcassets。"""
    root = ROOT / APP_NAME / "Resources"
    out = []
    android = root / "AndroidAssets"
    if android.exists():
        out.append(str(android.relative_to(ROOT)))
    return out


def main() -> None:
    sources = collect_sources()
    if not sources:
        raise SystemExit("没有找到 Swift 文件")
    metals = collect_metal()
    resources = collect_resources()

    assets_rel = f"{APP_NAME}/Resources/Assets.xcassets"
    info_rel = f"{APP_NAME}/Resources/Info.plist"

    # ---- 固定对象 ID -------------------------------------------------------
    proj_id = uid("project")
    main_group_id = uid("mainGroup")
    products_group_id = uid("productsGroup")
    app_group_id = uid("appGroup")
    src_group_id = uid("srcGroup")
    res_group_id = uid("resGroup")
    target_id = uid("target")
    product_ref_id = uid("productRef")
    sources_phase_id = uid("sourcesPhase")
    frameworks_phase_id = uid("frameworksPhase")
    resources_phase_id = uid("resourcesPhase")
    config_list_proj_id = uid("configListProj")
    config_list_target_id = uid("configListTarget")
    debug_proj_id = uid("debugProj")
    release_proj_id = uid("releaseProj")
    debug_target_id = uid("debugTarget")
    release_target_id = uid("releaseTarget")
    assets_ref_id = uid("assetsRef")
    info_ref_id = uid("infoRef")
    build_assets_id = uid("buildAssets")
    build_android_id = uid("buildAndroidAssets")
    android_ref_id = uid("androidRef")

    # ---- 文件引用 ----------------------------------------------------------
    file_refs = []
    build_files = []
    groups = {}

    for path in sources:
        name = os.path.basename(path)
        ref_id = uid("fileref", path)
        build_id = uid("buildfile", path)
        group_key = os.path.dirname(path)
        file_refs.append(
            f'\t\t{ref_id} /* {name} */ = {{isa = PBXFileReference; '
            f'lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = "<group>"; }};'
        )
        build_files.append(
            f'\t\t{build_id} /* {name} in Sources */ = {{isa = PBXBuildFile; '
            f'fileRef = {ref_id} /* {name} */; }};'
        )
        groups.setdefault(group_key, []).append((ref_id, name))

    # .metal 走 Resources 阶段：Xcode 会用资源处理规则编译成 default.metallib
    metal_build_entries = []
    for path in metals:
        name = os.path.basename(path)
        ref_id = uid("fileref", path)
        build_id = uid("buildfile", path)
        group_key = os.path.dirname(path)
        file_refs.append(
            f'\t\t{ref_id} /* {name} */ = {{isa = PBXFileReference; '
            f'lastKnownFileType = sourcecode.metal; path = {name}; sourceTree = "<group>"; }};'
        )
        metal_build_entries.append(
            f'\t\t{build_id} /* {name} in Resources */ = {{isa = PBXBuildFile; '
            f'fileRef = {ref_id} /* {name} */; }};'
        )
        groups.setdefault(group_key, []).append((ref_id, name))

    # 组树：BPPlayer/{App,Models,Net,Store,Motion,Views,Theme}
    sub_groups = []
    sub_group_children = []
    for group_key, entries in sorted(groups.items()):
        rel = group_key.replace(f"{APP_NAME}/", "", 1)
        gid = uid("group", rel)
        children = "\n".join(
            f'\t\t\t\t{rid} /* {n} */,' for rid, n in entries
        )
        sub_groups.append(
            f'\t\t{gid} /* {rel} */ = {{\n'
            f'\t\t\tisa = PBXGroup;\n'
            f'\t\t\tchildren = (\n{children}\n\t\t\t);\n'
            f'\t\t\tpath = {rel};\n'
            f'\t\t\tsourceTree = "<group>";\n'
            f'\t\t}};'
        )
        sub_group_children.append(f'\t\t\t\t{gid} /* {rel} */,')

    pbxproj = f'''// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
{chr(10).join(build_files)}
		{build_assets_id} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {assets_ref_id} /* Assets.xcassets */; }};
		{build_android_id} /* AndroidAssets in Resources */ = {{isa = PBXBuildFile; fileRef = {android_ref_id} /* AndroidAssets */; }};
{chr(10).join(metal_build_entries)}
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
		{product_ref_id} /* {APP_NAME}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {APP_NAME}.app; sourceTree = BUILT_PRODUCTS_DIR; }};
		{assets_ref_id} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; }};
		{android_ref_id} /* AndroidAssets */ = {{isa = PBXFileReference; lastKnownFileType = folder; path = AndroidAssets; sourceTree = "<group>"; }};
		{info_ref_id} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};
{chr(10).join(file_refs)}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		{frameworks_phase_id} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{main_group_id} = {{
			isa = PBXGroup;
			children = (
				{app_group_id} /* {APP_NAME} */,
				{products_group_id} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{products_group_id} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{product_ref_id} /* {APP_NAME}.app */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
		{app_group_id} /* {APP_NAME} */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(sub_group_children)}
				{res_group_id} /* Resources */,
			);
			path = {APP_NAME};
			sourceTree = "<group>";
		}};
		{res_group_id} /* Resources */ = {{
			isa = PBXGroup;
			children = (
				{assets_ref_id} /* Assets.xcassets */,
				{android_ref_id} /* AndroidAssets */,
				{info_ref_id} /* Info.plist */,
			);
			path = Resources;
			sourceTree = "<group>";
		}};
{chr(10).join(sub_groups)}
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{target_id} /* {APP_NAME} */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {config_list_target_id} /* Build configuration list for PBXNativeTarget "{APP_NAME}" */;
			buildPhases = (
				{sources_phase_id} /* Sources */,
				{frameworks_phase_id} /* Frameworks */,
				{resources_phase_id} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = {APP_NAME};
			productName = {APP_NAME};
			productReference = {product_ref_id} /* {APP_NAME}.app */;
			productType = "com.apple.product-type.application";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{proj_id} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1500;
				LastUpgradeCheck = 1500;
				TargetAttributes = {{
					{target_id} = {{
						CreatedOnToolsVersion = 15.0;
					}};
				}};
			}};
			buildConfigurationList = {config_list_proj_id} /* Build configuration list for PBXProject "{APP_NAME}" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
				"zh-Hans",
			);
			mainGroup = {main_group_id};
			productRefGroup = {products_group_id} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{target_id} /* {APP_NAME} */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{resources_phase_id} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{build_assets_id} /* Assets.xcassets in Resources */,
				{build_android_id} /* AndroidAssets in Resources */,
{chr(10).join(f'				{uid("buildfile", m)} /* {os.path.basename(m)} in Resources */,' for m in metals)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{sources_phase_id} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{chr(10).join(f'\t\t\t\t{uid("buildfile", p)} /* {os.path.basename(p)} in Sources */,' for p in sources)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		{debug_proj_id} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;
				CLANG_ANALYZER_NONNULL = YES;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				ENABLE_TESTABILITY = YES;
				GCC_C_LANGUAGE_STANDARD = gnu17;
				GCC_DYNAMIC_NO_PIC = NO;
				GCC_NO_COMMON_BLOCKS = YES;
				GCC_OPTIMIZATION_LEVEL = 0;
				GCC_PREPROCESSOR_DEFINITIONS = (
					"DEBUG=1",
					"$(inherited)",
				);
				IPHONEOS_DEPLOYMENT_TARGET = {DEPLOY_TARGET};
				MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
				MTL_FAST_MATH = YES;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = iphoneos;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
			}};
			name = Debug;
		}};
		{release_proj_id} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;
				CLANG_ANALYZER_NONNULL = YES;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				ENABLE_NS_ASSERTIONS = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				GCC_C_LANGUAGE_STANDARD = gnu17;
				GCC_NO_COMMON_BLOCKS = YES;
				IPHONEOS_DEPLOYMENT_TARGET = {DEPLOY_TARGET};
				MTL_ENABLE_DEBUG_INFO = NO;
				MTL_FAST_MATH = YES;
				SDKROOT = iphoneos;
				SWIFT_COMPILATION_MODE = wholemodule;
				VALIDATE_PRODUCT = YES;
			}};
			name = Release;
		}};
		{debug_target_id} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGN_ENTITLEMENTS = {APP_NAME}/Resources/{APP_NAME}.entitlements;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_TEAM = "{TEAM_ID}";
				ENABLE_PREVIEWS = YES;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = {info_rel};
				INFOPLIST_KEY_CFBundleDisplayName = "BP Player";
				INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.entertainment";
				INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
				INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents = YES;
				INFOPLIST_KEY_UILaunchScreen_Generation = YES;
				INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad = "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
				INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone = "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				OTHER_LDFLAGS = "-lz";
				MARKETING_VERSION = 1.0.0;
				PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = {SWIFT_VERSION};
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{release_target_id} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGN_ENTITLEMENTS = {APP_NAME}/Resources/{APP_NAME}.entitlements;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_TEAM = "{TEAM_ID}";
				ENABLE_PREVIEWS = YES;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = {info_rel};
				INFOPLIST_KEY_CFBundleDisplayName = "BP Player";
				INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.entertainment";
				INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
				INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents = YES;
				INFOPLIST_KEY_UILaunchScreen_Generation = YES;
				INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad = "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
				INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone = "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				OTHER_LDFLAGS = "-lz";
				MARKETING_VERSION = 1.0.0;
				PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = {SWIFT_VERSION};
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{config_list_proj_id} /* Build configuration list for PBXProject "{APP_NAME}" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{debug_proj_id} /* Debug */,
				{release_proj_id} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{config_list_target_id} /* Build configuration list for PBXNativeTarget "{APP_NAME}" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{debug_target_id} /* Debug */,
				{release_target_id} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = {proj_id} /* Project object */;
}}
'''

    proj_dir = ROOT / f"{APP_NAME}.xcodeproj"
    proj_dir.mkdir(exist_ok=True)
    (proj_dir / "project.pbxproj").write_text(pbxproj, encoding="utf-8")

    # 共享 scheme，保证 CI 里 xcodebuild -scheme 能直接用
    scheme_dir = proj_dir / "xcshareddata" / "xcschemes"
    scheme_dir.mkdir(parents=True, exist_ok=True)
    scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1500" version="1.7">
   <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
            <BuildableReference
               BuildableIdentifier="primary"
               BlueprintIdentifier="{target_id}"
               BuildableName="{APP_NAME}.app"
               BlueprintName="{APP_NAME}"
               ReferencedContainer="container:{APP_NAME}.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"/>
   <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         <BuildableReference
            BuildableIdentifier="primary"
            BlueprintIdentifier="{target_id}"
            BuildableName="{APP_NAME}.app"
            BlueprintName="{APP_NAME}"
            ReferencedContainer="container:{APP_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         <BuildableReference
            BuildableIdentifier="primary"
            BlueprintIdentifier="{target_id}"
            BuildableName="{APP_NAME}.app"
            BlueprintName="{APP_NAME}"
            ReferencedContainer="container:{APP_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration="Debug"/>
   <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
'''
    (scheme_dir / f"{APP_NAME}.xcscheme").write_text(scheme, encoding="utf-8")

    print(f"✓ 生成 {proj_dir.relative_to(ROOT)}")
    print(f"  Swift 文件 {len(sources)} 个:")
    for s in sources:
        print(f"    - {s}")


if __name__ == "__main__":
    main()
