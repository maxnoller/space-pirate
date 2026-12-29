# Blood workspace

The native game, in [Blood](https://github.com/anomalyco/blood) 0.0.26 (pinned in `workspace.blood`).

```sh
eval "$(./toolchain.sh)"           # compiler and clang, below ~/.local/share/blood
blood check && blood test && blood lint
blood build app.main -o build/app && ./build/app
```

| Package | What |
|---|---|
| `vec` | vector maths |
| `flight` | flight assist, from `game/scripts/ship/flight_model.gd` |
| `app` | a program that uses both |

`blood guide` and `blood guide std` print the language and library reference for exactly this version.
