# Releasing (maintainer notes)

How to cut a versioned release of the KrZ-W/Prowlarr fork. See
[../FORK.md](../FORK.md#versioning) for the versioning scheme.

> **Note:** this clone has a single remote, `origin` = `KrZ-W/Prowlarr`. Upstream release
> tags are fetched by URL: `git fetch https://github.com/Prowlarr/Prowlarr.git tag v<ver>`.

## Version format recap

```
git tag / GitHub release :  v<upstream-version>+krzw.<N>     e.g. v3.2.1.5871+krzw.1
docker image tag         :  <upstream-version>-krzw.<N>      e.g. 3.2.1.5871-krzw.1
```

- `<upstream-version>` = the Prowlarr version `personal/all-features-master` is rebased
  onto. Confirm it with:

  ```bash
  git describe --tags --abbrev=0 --match 'v*' --exclude '*krzw*' personal/all-features-master
  ```

- `<N>` starts at `1` for each new upstream base and increments for subsequent fork
  releases on that **same** base. After a rebase onto a newer upstream, reset to `1`.

## Steps

1. **Make sure `personal/all-features-master` is in the state you want to ship** and the
   image builds (the `docker-image.yml` workflow builds branch pushes).

2. **Update `CHANGELOG.md`:**
   - Move the entries under `[Unreleased]` into a new
     `## [v<ver>+krzw.<N>] — based on Prowlarr <upstream-version>` section.
   - Reset `[Unreleased]` to `_Nothing yet._`.
   - Update the two link-reference lines at the bottom of the file.

3. **Commit** the changelog (and any doc updates):

   ```bash
   git commit -am "docs: release v3.2.1.5871+krzw.1"
   git push origin personal/all-features-master
   ```

4. **Tag and push the tag.** The `+` is fine in a git tag:

   ```bash
   git tag -a 'v3.2.1.5871+krzw.1' -m 'Fork release based on Prowlarr 3.2.1.5871'
   git push origin 'v3.2.1.5871+krzw.1'
   ```

   This triggers `docker-release.yml`, which builds and pushes the immutable image tag
   `ghcr.io/krz-w/prowlarr:3.2.1.5871-krzw.1` (it maps `+` → `-` automatically).

5. **Create the GitHub release** from the tag, using the changelog section as the body:

   ```bash
   gh release create 'v3.2.1.5871+krzw.1' \
     --repo KrZ-W/Prowlarr \
     --title 'v3.2.1.5871+krzw.1' \
     --notes-file <(sed -n '/## \[v3.2.1.5871+krzw.1\]/,/## \[/p' CHANGELOG.md | sed '$d')
   ```

## After rebasing onto a newer upstream

1. Fetch the new upstream release tag by URL
   (`git fetch https://github.com/Prowlarr/Prowlarr.git tag v<ver>`), then rebase the
   aggregate's fork commits onto it on a working branch
   (`git rebase --onto v<new> v<old>` from `personal/all-features-master`), build, run the
   Core tests and the frontend lint/build, and replace the aggregate. Archived topic
   branches are not rebased.
   Bump the `APP_VERSION` and `PACKAGE_VERSION` defaults in the `Dockerfile` to the new upstream
   version: they stamp branch and local builds (release builds take both from the tag). Leaving
   the source placeholder `10.0.0.*` would make the image a development build again.
2. Re-confirm the new `<upstream-version>` with the `git describe` command above.
3. Add an `[Unreleased]` → new-version section noting the rebase, then release as
   `v<new-upstream-version>+krzw.1`.

## CI overview

| Workflow | Trigger | Produces |
|---|---|---|
| `docker-image.yml` | push to `personal/**` (the aggregate; topic branches build nothing, use *Run workflow* on one if an image is needed) | `:latest` (primary branch), `:<branch>`, `:sha-<short>` |
| `docker-release.yml` | push of a `v*` tag | `:<upstream-version>-krzw.<N>` (immutable release image) |
