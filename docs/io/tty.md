# node:tty

The [common tty contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/tty.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/tty` of node-js.

## Terminal identity and state

`src/tty.ts` forwards ReadStream, WriteStream and WindowSize from the
private process stream module. Its only native predicate, `isTerminal` in
`src/process/native.mojo` with `src/process/native.rules.json`, calls
isatty with the int32
descriptor. An invalid or non-terminal descriptor reports false.
This query uses no mutable program state and can run on any thread.
On Linux only, the same process module supplies
`terminalSize`, a single TIOCGWINSZ call. It returns the two uint16
dimensions packed in a uint32, or absence when the output reports
no size. Waiting for a size never enters the stream read path. Neither call retains an address.

The process endpoint owns its mode and size. Use Linux termios to
save settings, configure raw mode and restore the saved settings on
leaving it. Read the window via TIOCGWINSZ. Report errors on a pipe
using the code of the common operation. Transmit control sequences
through the same writer as other bytes. Closing a borrowed wrapper
does not close a process descriptor.

## Proof

The runner repeats the installed standard stream client first on
pipes and then in a pseudo-terminal of 80 columns by 24 rows. Compare
cursor movement and console clearing as bytes, window size and restored
mode. A non-terminal never receives an implicit cursor sequence.

### Files of tty

- `src/tty.ts`
