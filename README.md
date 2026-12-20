# template

A [copier](https://copier.readthedocs.io) template for new projects.

## Create a project

```sh
uvx copier@9.19.1 copy gh:christophe-dufour/template ~/Code/<name>/main
cd ~/Code/<name>/main
just bootstrap
```

## Bring template changes into a project

```sh
copier update
```

## Change the template

The generated repository's files are in [template/](template/), rendered with `[[ ]]` and `[% %]` (see [copier.yml](copier.yml)). `just test` generates repositories from the working tree and checks them.

Each kind of part is a minimal working project of its stack; `www/` links to `web/`, as both start from the same files.
