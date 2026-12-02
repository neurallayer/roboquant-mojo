# lib

This directory holds the **precompiled** Mojo package for the roboquant framework.

The source code lives in `../roboquant/`; `pixi run precompile`
(`mojo precompile -I lib roboquant/ -o lib/roboquant.mojoc`) compiles it to
`lib/roboquant.mojoc`, which is then put on the module path with `-I lib` to
speed up builds. The generated `*.mojoc` files are gitignored; only this README
is tracked.
