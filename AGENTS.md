This is a Blood workspace (`workspace.blood` lists member packages): programs in `apps/`, packages in `pkg/`.
What belongs where, and the conventions: `docs/architecture.md`.

Run `eval "$(scripts/toolchain.sh)"` first, in every new shell: it puts the pinned compiler on the path.
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test --release` after edits (both auto-sync disk), and `soak` after changes to the rules or the world.
