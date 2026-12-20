# Tooling

- **TOOL-2** Name every part's recipes, every lefthook command and every CI check and deploy job with a shared verb: `setup`, `fmt`, `lint`, `test`, `build`, `check`, `run` or `deploy`; a job is named `<emoji> <verb> [<what>]`, and one named after a part runs `just <part>::<verb>`, one naming nothing `just <verb>`.
