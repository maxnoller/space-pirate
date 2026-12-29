# The native game

In [Blood](https://github.com/anomalyco/blood) 0.0.26 (pinned in `workspace.blood`). What belongs where, the
conventions and the porting order: [docs/blood-port.md](../docs/blood-port.md).

```sh
eval "$(./toolchain.sh)"           # compiler and clang, below ~/.local/share/blood
blood check && blood test && blood lint
parity/make.sh                     # rewrites parity/data from the GDScript game (needs Godot)
```

`blood guide` and `blood guide std` print the language and library reference for exactly this version.
