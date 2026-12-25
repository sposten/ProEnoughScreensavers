# Pro Enough Screensavers: source

The source of 84 free 3D screensavers by Sam Posten, ProEnough LLC. To install the finished screensavers, see
[All 84 Free Screensavers for Windows and Mac](https://proenough.com/posts/all-screensavers-windows-mac/).

| Folder | What is in it |
| :--- | :--- |
| `classic/` | The original 22, for Windows: C# and OpenGL 3.3, one folder each |
| `v2/` | The 62 Screensavers 2.0, for Mac: Swift and Metal. `Models5/` holds the models of the eight newest, made by the Blender scripts in `Tools/bl/` |
| `v2/win/` | A C# and OpenGL 4.1 engine that runs three of the 62 so far: Fold City V2, Event Horizon V2 and Island Resort |

The Mac versions of the original 22 are not included.

## License

© 2026 Sam Posten, ProEnough LLC.

- **Code** (programs, shaders, scripts): [GNU GPL version 3](LICENSE-CODE.txt).
- **Art** (models, textures, pictures, and the design of the characters and scenes): [CC BY-SA 4.0](LICENSE-ART.txt).

Both let you use, change and share the work, including commercially, if you give credit and share your version under the same license.
There is no warranty. The licenses do not cover the Pro Enough name or logo.

Credit it like this:

> Based on the Pro Enough Screensavers by Sam Posten, ProEnough LLC (proenough.com). Code: GPLv3. Art: CC BY-SA 4.0. Changes: (what you changed).

[CREDITS.md](CREDITS.md) lists the models that need a second credit.

## Making a Linux version

- **Start with `classic/`.** Each `saver/*.cs` file holds one whole screensaver, with its shaders. The models in `saver/assets/` are ready to use.
- **Keep** the math, choreography, shaders and model loading. **Replace** the window, the settings, the HDR output (Direct3D 11) and `installer/`, which are Windows only.
- **`v2/win/` is already split that way.** Only `Engine/Windows.cs` needs Windows. The rest also draws on a Mac, through `win/Tools/Shot.cs`, which is a good example to copy.
- **The three `v2/win/` versions have not been tested on a real PC.** Their pictures have been compared with the Mac versions.
- **Linux has two display systems.** Decide between X11 and Wayland first; XScreenSaver is made for X11.
- **Get normal color working before HDR.** Each screensaver has a standard color path.
- **Check that it is moving the right way.** Animals and vehicles should travel nose first.
- **Use your own name for the project,** say that it is unofficial, and change the publisher and web address in the installer.

## Building

- `classic/<Name>`: run `build.ps1` on Windows. It needs nothing else.
- `v2`: run `./build.sh <Name>` on a Mac with Xcode's command line tools.
- `v2/win`: see [v2/README.md](v2/README.md).
