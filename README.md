# node-mojo

This package supplies [`node:` modules](docs/state.md) for Tsonic on Mojo.
It implements the same 2,560 exports and members as the declared
[JavaScript library](https://github.com/tsoniclang/node-js). See the
[platform differences](docs/differences.md) for limits on particular
operations. A compiled program runs without Node.js.

## Install and run a program

Create `pixi.toml` in an empty directory. Replace `file:///path/to/channel`
with the absolute URL of a channel containing the packages. This example
uses Linux x64 with glibc 2.38 or later.

```toml
[workspace]
name = "app"
channels = ["file:///path/to/channel", "https://conda.modular.com/max", "conda-forge"]
platforms = [{ subdir = "linux-64", glibc = "2.38" }]

[dependencies]
tsonic-mojo = "*"
mojo = "==1.3.0"
node-mojo = "*"

[tasks]
build = "tsonic-mojo build && mojo build -I out/mojo out/mojo/start.mojo -o app"
```

```sh
pixi install
pixi run tsonic-mojo new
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
pixi run tsonic-mojo check
pixi run build
./app
```

The program prints `report.txt`.

## Tests

Place `node-js`, `globals-mojo`, the built `tsonic-mojo` and this checkout
in the same directory. The revisions of the shared files are in
`form.json`. Set `TSONIC_MOJO` to the Mojo executable. Run `npm test`
to compare the shared files, run the language examples from `node-js`
and check the native modules. See the [design](docs/design.md) for
the checks and [differences](docs/differences.md) for platform details.
