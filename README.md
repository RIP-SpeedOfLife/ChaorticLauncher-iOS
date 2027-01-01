# Chaortic Launcher (iOS)

Minecraft: Java Edition launcher for iPhone and iPad, part of [Chaortic Launcher](https://github.com/RIP-SpeedOfLife/ChaorticLauncher) (Windows, Linux, macOS, Android).

It is a fork of [Angel Aura Amethyst for iOS](https://github.com/AngelAuraMC/Amethyst-iOS), which continues PojavLauncher and Boardwalk. Almost all of the hard work here is theirs. Please report problems with this app in [our issues](https://github.com/RIP-SpeedOfLife/ChaorticLauncher-iOS/issues), not to them.

**Beta: nobody on our team owns an iPhone.** We build it on GitHub's Macs and depend on testers to know how it behaves on real devices.

## What changed from Amethyst
- Chaortic name, icon, colors and its own app id, so both apps can be installed side by side
- Brazilian Portuguese and Spanish translations completed
- News page kept inside the app
- Built by GitHub Actions, including a test in Apple's Simulator

## Instalar / Install
You need iOS 14 or later and an iPhone 6s / iPad (5th generation) or newer.

1. Install [AltStore](https://altstore.io) or [SideStore](https://sidestore.io). On iOS 14.0 to 16.6.1, 16.7 RC and 17.0, [TrollStore](https://github.com/opa334/TrollStore) is better: it never expires and turns JIT on by itself.
2. Open the `.ipa` with that app. With a free Apple ID it must be refreshed every 7 days.
3. Turn on **JIT** before playing. Java needs it, and Apple only allows it through tools such as StikDebug or SideStore. See the [Amethyst guide](https://wiki.angelauramc.dev/wiki/faq/ios/JIT.html#what-are-the-methods-to-enable-jit).

iOS 26 and later is the most fragile case: some devices need StikDebug to stay connected while you play, and some versions may not open.

## Build
On a Mac with Xcode, JDK 8, `cmake`, `ldid` and GNU make: `gmake package PLATFORM=2`. See [.github/workflows/ios.yml](.github/workflows/ios.yml).

## License
[GPLv3](LICENSE), the same as Amethyst. Not affiliated with Mojang, Microsoft or Apple. Minecraft is a trademark of Mojang AB.

## Amethyst contributors
Amethyst is amazing, and surprisingly stable, and it wouldn't be this way without the commmunity that helped and contribute to the project! Some notable names:

crystall1nedev - Project manager, iOS port developer  
khanhduytran0 - iOS port developer  
artdeell  
Mathius-Boulay  
zhuowei  
jkcoxson   
Diatrus 

## Third party components and their licenses
- [Caciocavallo](https://github.com/PojavLauncherTeam/caciocavallo): [GNU GPLv2 License](https://github.com/PojavLauncherTeam/caciocavallo/blob/master/LICENSE).
- [jsr305](https://code.google.com/p/jsr-305): [3-Clause BSD License](http://opensource.org/licenses/BSD-3-Clause).
- [Boardwalk](https://github.com/zhuowei/Boardwalk): [Apache 2.0 License](https://github.com/zhuowei/Boardwalk/blob/master/LICENSE) 
- [GL4ES](https://github.com/ptitSeb/gl4es) by @lunixbochs @ptitSeb: [MIT License](https://github.com/ptitSeb/gl4es/blob/master/LICENSE).
- [Mesa 3D Graphics Library](https://gitlab.freedesktop.org/mesa/mesa): [MIT License](https://docs.mesa3d.org/license.html).
- [MetalANGLE](https://github.com/khanhduytran0/metalangle) by @kakashidinho and ANGLE team: [BSD 2.0 License](https://github.com/kakashidinho/metalangle/blob/master/LICENSE).
- [MoltenVK](https://github.com/KhronosGroup/MoltenVK): [Apache 2.0 License](https://github.com/KhronosGroup/MoltenVK/blob/master/LICENSE).
- [openal-soft](https://github.com/kcat/openal-soft): [LGPLv2 License](https://github.com/kcat/openal-soft/blob/master/COPYING).
- [Azul Zulu JDK](https://www.azul.com/downloads/?package=jdk): [GNU GPLv2 License](https://openjdk.java.net/legal/gplv2+ce.html).
- [LWJGL3](https://github.com/PojavLauncherTeam/lwjgl3): [BSD-3 License](https://github.com/LWJGL/lwjgl3/blob/master/LICENSE.md).
- [LWJGLX](https://github.com/PojavLauncherTeam/lwjglx) (LWJGL2 API compatibility layer for LWJGL3): unknown license.
- [LWJGL 3.4.1 for iOS](https://github.com/AngelAuraMC/lwjgl3) and [SPIRV-Cross](https://github.com/KhronosGroup/SPIRV-Cross) (Minecraft 26.1+), built from source by `.github/workflows/lwjgl.yml`: BSD-3 / Apache 2.0.
- [MobileGlues](https://github.com/MobileGL-Dev/MobileGlues): LGPL 2.1, with the patches in `ferramentas/remendos`.
- The GLFW bridge changes for Minecraft 26.1 and 26.2 come from @ryanmurf ([Amethyst-iOS#293](https://github.com/AngelAuraMC/Amethyst-iOS/pull/293)).
- [DBNumberedSlider](https://github.com/khanhduytran0/DBNumberedSlider): [Apache 2.0 License](https://github.com/immago/DBNumberedSlider/blob/master/LICENSE)
- [fishhook](https://github.com/khanhduytran0/fishhook): [BSD-3 License](https://github.com/facebook/fishhook/blob/main/LICENSE).
- [shaderc](https://github.com/khanhduytran0/shaderc) (used by Vulkan rendering mods): [Apache 2.0 License](https://github.com/google/shaderc/blob/main/LICENSE).
- [NRFileManager](https://github.com/mozilla-mobile/firefox-ios/tree/b2f89ac40835c5988a1a3eb642982544e00f0f90/ThirdParty/NRFileManager): [MPL-2.0 License](https://www.mozilla.org/en-US/MPL/2.0)
- [AltKit](https://github.com/rileytestut/AltKit)
- [UnzipKit](https://github.com/abbeycode/UnzipKit): [BSD-2 License](https://github.com/abbeycode/UnzipKit/blob/master/LICENSE).
- [DyldDeNeuralyzer](https://github.com/xpn/DyldDeNeuralyzer): bypasses Library Validation for loading external runtime
- Thanks to [MCHeads](https://mc-heads.net) for providing Minecraft avatars.
