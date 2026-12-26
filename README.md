# @tsonic/node-mojo

Use Node 26.13.1 or later in the 26 series on Linux x64 with glibc 2.38 or later, or macOS 13.5 or later on Apple silicon. Keep optional dependencies enabled so npm can select the native compiler. [Set up the project](https://github.com/tsoniclang/tsonic/blob/main/docs/handbook/start/install.md).

`npm install @tsonic/node-mojo`

This package supplies [`node:` modules](https://github.com/tsoniclang/node-mojo/blob/main/docs/state.md) for Tsonic on Mojo.
It implements the same 2,560 exports and members as the declared
[JavaScript library](https://github.com/tsoniclang/node-js). See the
[platform differences](https://github.com/tsoniclang/node-mojo/blob/main/docs/differences.md) for limits on particular
operations. A compiled program runs without Node.js.

## Install and run a program

On Apple silicon use native arm64 Pixi, install the Xcode Command Line Tools and set `platforms = ["osx-arm64"]` in place of the Linux line below. Build with Mojo 1.3.0. Native programs can run from macOS 11 if their linked libraries support it.

On Linux x64 with glibc 2.38 or later, create
`pixi.toml` for the native packages.

```toml
[workspace]
name = "app"
channels = ["https://conda.modular.com/max", "conda-forge"]
platforms = [{ subdir = "linux-64", glibc = "2.38" }]

[dependencies]
mojo = "==1.3.0"
icu = ">=74,<100"
openssl = ">=3.5,<4"
libzlib = ">=1.3,<2"
libbrotlidec = ">=1.2,<2"
c-ares = ">=1.34,<2"
libnghttp2 = ">=1.69,<2"
libbrotlienc = ">=1.2,<2"
zstd = ">=1.5,<2"
```

Install the compiler and library with npm.

```sh
pixi install
npm init -y
npm install --save-dev tsonic @tsonic/mojo
npm install @tsonic/node-mojo
npx tsonic new mojo
```

Replace `src/main.ts` with this program.

```ts
import { basename } from "node:path";
import { stdout } from "node:process";

export function main(): void {
    const file = basename("orders/report.txt");
    const out = stdout();
    out.write(file + "\n");
}
```

Build the program and run it.

```sh
pixi run npx tsonic check
pixi run npx tsonic build
pixi run mojo build -I out/mojo out/mojo/start.mojo -o app
./app
```

The program prints `report.txt`.
