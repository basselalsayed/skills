# Cleanup targets

Every target `clean.sh` knows, what removing it costs, and the manual steps for things the scripts will not delete. The allowlist itself is the table in `scripts/lib.sh`; this file explains it.

## Safe tier

Caches that rebuild themselves. Cleaning costs time on the next build, install, launch or page load, and nothing else. `clean.sh --all-safe` covers all of them.

### Xcode and simulators

| Target | Location | After cleaning |
| --- | --- | --- |
| `xcode-derived-data` | `~/Library/Developer/Xcode/DerivedData` | Next Xcode build is a full rebuild and re-index. Skipped while Xcode is open. |
| `xcode-previews` | `~/Library/Developer/Xcode/UserData/Previews` | SwiftUI previews rebuild on first use. Skipped while Xcode is open. |
| `xcode-device-support` | `~/Library/Developer/Xcode/{iOS,watchOS,tvOS,visionOS} DeviceSupport` | Xcode copies symbols again the next time a device is connected (a few minutes). |
| `sim-caches` | `~/Library/Developer/CoreSimulator/Caches` | Rebuilt when a simulator next boots. |
| `sim-unavailable` | runs `xcrun simctl delete unavailable` | Removes simulators whose runtime is already gone. They could not be booted anyway. |
| `swiftpm-cache` | `~/Library/Caches/org.swift.swiftpm` | Swift packages download again on the next resolve. |
| `carthage-cache` | `~/Library/Caches/org.carthage.CarthageKit` | Dependencies download again on the next `carthage update`. |
| `cocoapods-cache` | `~/Library/Caches/CocoaPods` | Pods download again on the next `pod install`. |
| `ios-updates` | `~/Library/iTunes/{iPhone,iPad} Software Updates` | Downloaded iOS installers (several GB each). Downloaded again only if a device restore needs one. |

### JavaScript

| Target | Location | After cleaning |
| --- | --- | --- |
| `npm-cache` | `~/.npm/_cacache`, `_npx`, `_logs` | Packages download again on the next install; `npx` tools download again on next use. |
| `yarn-cache` | `~/Library/Caches/Yarn` | Packages download again. |
| `pnpm-store` | runs `pnpm store prune` | Removes only packages that no project links to. Existing projects keep working. |
| `pnpm-cache` | `~/Library/Caches/pnpm` | Registry metadata is fetched again. |
| `bun-cache` | `~/.bun/install/cache` | Packages download again. |
| `deno-cache` | `~/Library/Caches/deno` | Modules download and compile again. |
| `node-tool-caches` | `~/Library/Caches/{node-gyp,electron,electron-builder,typescript}` | Node headers, Electron binaries and type definitions download again when a build needs them. |

### Python, Go, Rust, JVM, Android

| Target | Location | After cleaning |
| --- | --- | --- |
| `pip-cache` | `~/Library/Caches/pip` | Wheels download or build again. |
| `uv-cache` | `~/.cache/uv` | Packages download again. Existing virtual environments keep working. |
| `poetry-cache` | `~/Library/Caches/pypoetry/artifacts`, `cache` | Packages download again. Poetry's virtualenvs, which live in the same parent folder, are not touched. |
| `precommit-cache` | `~/.cache/pre-commit` | Hook environments are rebuilt on the next commit. |
| `go-build-cache` | `~/Library/Caches/go-build` | Next `go build` compiles everything again. |
| `go-mod-cache` | runs `go clean -modcache` | Modules download again on the next build. |
| `cargo-cache` | `~/.cargo/registry/{cache,src}`, `~/.cargo/git/{checkouts,db}` | Crates download again on the next build. |
| `gradle-cache` | `~/.gradle/caches` | Next build downloads dependencies again, which can take a while. Skipped while a Gradle daemon is running. |
| `gradle-wrapper` | `~/.gradle/wrapper/dists` | `gradlew` downloads the Gradle version a project needs again. Skipped while a Gradle daemon is running. |
| `android-cache` | `~/.android/cache`, `~/.android/build-cache` | SDK tool metadata is fetched again. |
| `homebrew-cache` | `~/Library/Caches/Homebrew` | Only downloaded installers go. Installed formulae and casks are untouched. |

### Browsers

History, logins, bookmarks, extensions, cookies and open tabs live elsewhere in the profile and are untouched. Pages load a little slower at first. Each is skipped while the browser is open.

| Target | Location |
| --- | --- |
| `chrome-cache` | `~/Library/Caches/Google/Chrome`, plus cache folders in `~/Library/Application Support/Google/Chrome` |
| `edge-cache` | `~/Library/Caches/Microsoft Edge`, plus cache folders in `~/Library/Application Support/Microsoft Edge` |
| `brave-cache` | `~/Library/Caches/BraveSoftware/Brave-Browser`, plus cache folders in `~/Library/Application Support/BraveSoftware/Brave-Browser` |
| `arc-cache` | `~/Library/Caches/Arc`, plus cache folders in `~/Library/Application Support/Arc/User Data` |
| `firefox-cache` | `~/Library/Caches/Firefox` |

Safari keeps its cache inside a protected container, so there is no target for it. In Safari: Settings, Advanced, enable "Show features for web developers", then Develop, Empty Caches.

### Desktop apps built on Electron

`vscode-cache`, `cursor-cache`, `slack-cache`, `discord-cache`, `notion-cache`, `figma-cache`, `claude-desktop-cache`, `postman-cache`, `obsidian-cache`.

These apps store everything under `~/Library/Application Support/<App>`: settings, logins and local databases next to plain caches. The targets empty only folders with these exact names, at the top of the app's folder, one level down (a profile), or inside `Partitions/<name>`:

`Cache`, `Code Cache`, `GPUCache`, `DawnCache`, `DawnGraphiteCache`, `DawnWebGPUCache`, `GrShaderCache`, `GraphiteDawnCache`, `ShaderCache`, `CachedData`, `CachedExtensionVSIXs`, `CachedProfilesData`, `logs`

Nothing else in the app's folder is read or changed. The app starts a little slower once while it rebuilds the caches. Each target is skipped while its app is running. The App Store version of an app keeps its data in a sandbox container instead, where these targets find nothing.

### Other

| Target | Location | After cleaning |
| --- | --- | --- |
| `adobe-media-cache` | `~/Library/Application Support/Adobe/Common/{Media Cache Files,Media Cache,Peak Files}` | Premiere, After Effects and Audition rebuild previews and waveforms when a project is opened. Skipped while one of them is running. |
| `old-logs` | files in `~/Library/Logs` older than 7 days | Old app logs and crash reports are gone. Recent ones stay. |

## Review tier

These free real space but something is lost, or something must be run by hand to get it back. Ask about each one separately.

| Target | Location | What is lost |
| --- | --- | --- |
| `trash` | `~/.Trash` | Everything in the Trash, permanently. Most terminals cannot read the Trash without Full Disk Access; emptying it from Finder is simpler. |
| `xcode-archives` | `~/Library/Developer/Xcode/Archives` | Archived app builds and their dSYMs. Without the dSYM for a released build, its crash reports cannot be symbolicated. Keep archives of versions still in users' hands. |
| `sim-data` | runs `xcrun simctl erase all` | Every simulator returns to factory state: installed apps, their data, and logins inside simulators are gone. The simulators themselves stay. |
| `playwright-browsers` | `~/Library/Caches/ms-playwright` | Browser builds for Playwright, often 1 GB or more across versions. Tests fail until `npx playwright install` is run in each project. |
| `cypress-cache` | `~/Library/Caches/Cypress` | Cypress app binaries. Restore with `npx cypress install`. |
| `puppeteer-browsers` | `~/.cache/puppeteer` | Browser builds for Puppeteer. Restore with `npx puppeteer browsers install`. |
| `maven-repo` | `~/.m2/repository` | Dependencies download again, but artifacts installed locally with `mvn install` exist nowhere else and must be rebuilt. |
| `pub-cache` | `~/.pub-cache/{hosted,git}` | Dart and Flutter packages. `flutter pub get` restores them per project; tools installed with `dart pub global activate` must be activated again. |
| `cache:<name>` | `~/Library/Caches/<name>` | That one app's cache. Most apps rebuild it, but some keep offline content there (downloaded music, maps, previews) that must be downloaded again. Quit the app first. `com.apple.*` is always refused, and so is `pypoetry`, which holds virtualenvs (use `poetry-cache`). |

## Manual tier

`scan.sh` reports these and `clean.sh` refuses them. Explain the trade-off and hand the user the steps.

### Local AI models (`ai-models`)

Often the largest single item on a developer's Mac. Remove models with the tool that downloaded them, so its index stays correct.

```bash
ollama list                 # installed models and sizes
ollama rm <model>

hf cache ls                 # Hugging Face cache (older CLI: huggingface-cli scan-cache)
hf cache rm <repo>          # (older CLI: huggingface-cli delete-cache)
hf cache prune              # only revisions no branch or tag points at
```

LM Studio: delete models in the app's My Models view. Check `--help` before running the Hugging Face commands; their names changed between CLI versions.

### Language versions (`runtime-versions`)

Old Node, Python, Ruby, Rust and JDK versions add up. List them, keep what projects pin, and remove the rest with the version manager:

```bash
nvm ls            &&  nvm uninstall <version>
pyenv versions    &&  pyenv uninstall <version>
rbenv versions    &&  rbenv uninstall <version>
rustup toolchain list  &&  rustup toolchain uninstall <name>
sdk list java     &&  sdk uninstall java <version>
```

Global packages installed under a removed version go with it.

### Old Homebrew versions (`homebrew-old-versions`)

```bash
brew cleanup -n     # what would be removed, and how much space
brew cleanup        # remove old versions of installed packages and stale downloads
brew autoremove     # remove dependencies nothing needs any more
```

After `brew cleanup` an upgraded package can no longer be rolled back to its previous version without downloading it.

### Simulator runtimes (`sim-runtimes`)

Each iOS, watchOS, tvOS or visionOS runtime is several GB.

```bash
xcrun simctl runtime list                 # what is installed, with identifiers
xcrun simctl runtime delete <identifier>  # remove one
```

Or in Xcode: Settings, then Components (Platforms in older versions). A deleted runtime can be downloaded again from the same screen.

### Docker and other container tools (`docker`, `container-vms`)

```bash
docker system df          # what is using space
docker system prune       # stopped containers, unused networks, dangling images
docker system prune -a    # also every image not used by a container
docker builder prune      # build cache
docker volume prune       # unused volumes: this is where database data lives
```

`prune -a` means images are pulled or built again. `volume prune` can destroy data that exists nowhere else, so never suggest it without saying so. Docker Desktop also keeps one growing disk image; Settings, Resources shows its size limit.

Colima, OrbStack, Lima and Podman each keep a virtual machine disk in the user's home folder. The same `docker` commands work inside them. Deleting the machine (`colima delete`, `podman machine rm`) removes every image, container and volume in it.

### Android emulators (`android-avd`, `android-system-images`)

Remove devices in Android Studio's Device Manager, and system images in SDK Manager, so the IDE's records stay consistent. From the command line: `avdmanager delete avd -n <name>`.

### iPhone and iPad backups (`ios-backups`)

Stored in `~/Library/Application Support/MobileSync/Backup`. Delete them in Finder: connect or select the device, General, Manage Backups. Or System Settings, General, Storage, iOS Files. A local backup may be the only copy of that device's data, so check that an iCloud backup or a newer local one exists first.

### GarageBand and Logic sounds (`music-libraries`)

Instrument and loop libraries live in `/Library`, outside the home folder. Remove them in System Settings, General, Storage, Music Creation, or in the app's Sound Library manager. They can be downloaded again.

### Time Machine local snapshots (`tm-snapshots`)

macOS removes these on its own when space is needed, so they rarely need attention. To check: `tmutil listlocalsnapshots /`. Removing one by hand (`tmutil deletelocalsnapshots <date>`) is harmless to the backup disk but gives up that local restore point.

### Things only macOS can show

System Settings, General, Storage lists items the scripts cannot read without Full Disk Access: Messages attachments, Mail downloads, Podcasts and TV downloads, and Photos. Its recommendations (Store in iCloud, Optimise Storage, Empty Trash Automatically) are safe to suggest.

### Git worktrees (listed by `suggest.sh`)

A linked worktree is a second checkout of a repository, and one left over from finished work can hold a full set of dependencies and build output. `suggest.sh` lists each one with its size and branch. It finds them from the `.git` file in the folder and reads the branch from the `HEAD` file that points to. It never runs git, because a repository's own configuration can name commands that git runs even for `git status`. So it does not know whether a worktree has uncommitted work: run `git status` there before removing one.

```bash
git worktree list                 # from the main checkout
git worktree remove <path>        # refuses if the worktree has uncommitted changes
git worktree prune                # forget worktrees whose folder is already gone
```

Never move a worktree or a repository to the Trash: git keeps a record of the worktree in the main checkout, and uncommitted work goes with the folder. `trash.sh` refuses a `.git` entry itself and any folder that has one anywhere below it, whatever the case of that name. `node_modules` folders are not searched.

A worktree whose `.git` file points to a folder that no longer exists, or that cannot be opened, is still listed, with "branch unknown; its git folder is missing or cannot be opened". The branch is read only when that folder lies where `suggest.sh` is allowed to look (not in `~/Library`, a dot-folder or, without `--personal`, a personal folder) and its `HEAD` is a plain file; otherwise the row says "branch unknown".

## Never touched

- Anything outside the home folder: `/Library`, `/System`, `/private/var`, `/Applications`.
- `~/Library/Application Support` apart from the named cache folders listed above, and all of `Containers`, `Group Containers`, `Preferences`, `Keychains`, `Mail`, `Messages`, `Mobile Documents` (iCloud Drive), `CloudStorage`.
- Photo, Music and TV libraries.
- Apple's own caches (`~/Library/Caches/com.apple.*`). macOS manages these, and several are protected anyway.

## Keep list

`~/.config/mac-cleanup/keep` holds what the user never wants cleaned. One entry per line; blank lines and lines starting with `#` are ignored.

- An entry that starts with `~/` or `/` is a path. It must name at least one folder or file and be written without `.`, `..` or `//`, and without ` #` in it. `trash.sh` refuses that path, anything under it and any folder that contains it. `clean.sh` skips a target one of whose folders is that path, lies under it or contains it. This includes the folder `pnpm` or `go` reports for `pnpm-store` and `go-mod-cache`.
- Any other entry must be a clean target: an id from `scan.sh`, or `cache:<name>`.

A `#` only starts a comment at the beginning of a line; `npm-cache  # never` is not a valid entry. For the same reason a folder whose path contains ` #` (a space, then `#`) cannot be put on the keep list: keep its parent folder instead. A line that is none of the above stops `scan.sh`, `clean.sh` and `trash.sh` with a message naming the file and the line number. So do a keep list that is a symlink and one that cannot be read. There is no flag or environment variable that turns the keep list off.

A path entry that does not exist is allowed, since it may exist later, but each run prints "keep list line N: <path> does not exist, so it protects nothing yet". That is most often a typo.

A path that exists, and a `cache:<name>` whose folder exists, is matched by what it is on disk: the scripts ask the file system whether two names are the same folder, so every spelling it accepts is covered (another case, an accented letter typed in another Unicode form). A path that does not exist yet can only be matched by its spelling, ignoring case for the letters A to Z and nothing else. Target ids are plain ASCII and match in any case.

`scan.sh` marks kept targets and leaves them out of the reclaimable totals.

## Log

Every `--apply` run of `clean.sh` and `trash.sh` appends to `~/.local/state/mac-cleanup/operations.log`, one tab-separated line per event: time, action, size, detail. An `apply` line records the command, then one line follows for each target or path cleaned or moved, and one for each skip or refusal with its reason.

The scripts check the log before they change anything. If its folder, a folder above it (`~/.local`, `~/.local/state`) or the file is a symlink, or it belongs to another user or cannot be appended to, they exit with status 3. A dry run in that state says that its preview could not be recorded. They check again before each deletion or move: when a line could not be written they stop with status 3 and say what had been done up to then. The log is kept outside `~/Library/Logs` because the `old-logs` target deletes files there.

A dry run writes nothing to the log. It does create the folder `~/.local/state/mac-cleanup` if it is missing, and it writes one small file to `previews/` there: the record that ties a later `--apply` to this dry run. Records are used up by the apply and removed after a day otherwise.

## How the scripts stay safe

- Dry run is the default. Nothing changes without `--apply`.
- `--apply` only runs a list that a dry run showed in the last 30 minutes. The dry run records the exact list, `--apply` must match it, and the record is used up by one apply, also when two are started at once. Otherwise the script exits with status 4. The 30 minutes cannot be changed from outside the script. This guarantees one thing: the list was printed before anything was removed. It does not prove that a person saw the list or agreed to it. Whoever runs the scripts, an agent included, can run both steps without asking. Getting the user's approval is a rule for the agent in `SKILL.md`, outside what the scripts can enforce.
- `clean.sh --apply` deletes nothing at all when the list contains a name that is unknown or not allowed, or a `cache:<name>` with no folder of exactly that name (status 1). When it ran but every target was skipped, it exits with status 5, not 0.
- `cache:<name>` is accepted only when `~/Library/Caches` has a folder with exactly that name, byte for byte. The rules for Apple's caches and for the keep list are therefore always applied to the name the folder really has.
- Every `--apply` run is logged, and nothing is changed when the log cannot be written.
- Targets and paths on the user's keep list are skipped or refused.
- `clean.sh` takes target ids, never paths. The ids map to a fixed table in `lib.sh`.
- Four targets run a tool instead of emptying a folder: `pnpm-store` (`pnpm store prune`), `go-mod-cache` (`go clean -modcache`), `sim-unavailable` (`xcrun simctl delete unavailable`) and `sim-data` (`xcrun simctl erase all`). Every such tool, and `brew` during a scan, is started from `/`, so a `go.mod`, `package.json` or version file in the current folder cannot change which version runs; `go` is also told not to fetch another toolchain. For pnpm and go the script first asks the tool which folder it would clean. The tool is run only when that is its default folder (`~/go/pkg/mod`; `~/Library/pnpm/store`, `~/.local/share/pnpm/store` or `~/.pnpm-store`, each optionally with one `v<number>` folder below it) and the folder passes the same checks as any other, keep list included. A tool that reports another folder, as it will when `GOMODCACHE` or pnpm's `store-dir` is set, is not run: the target is skipped and the run exits with status 1, a dry run too. Clean such a folder with the tool yourself.
- Before emptying a folder, the script checks that it is a real directory inside the home folder, owned by the current user, not a symlink and not reached through one.
- Folders are emptied, not removed, so their permissions and the apps that expect them are unaffected.
- Inside an app's data folder, only folders with a known cache name are emptied, and only at fixed depths.
- The scripts refuse to run as root, and never call `sudo`.
- `trash.sh` moves, never deletes, and never overwrites something already in the Trash.
- `trash.sh` refuses every top-level folder of the home directory, any folder with a git repository or worktree anywhere in it, and more than 25 items or 5 GB in one run unless `--bulk` is given. It moves nothing when `~/.Trash` is a symlink or not the user's own folder.
- Names that decide what is protected (`~/Library`, the standard folders, dot-folders, `com.apple.*` caches, keep-list entries) are compared by spelling with the letters A to Z folded to lower case, and nothing else folded. In these places the scripts also ask the file system whether a path is the protected folder or lies in it, which covers the spellings a comparison of letters cannot: `~/Library` in `trash.sh`; the home folder, `~/Library`, the personal folders and the home folder's dot-entries for `suggest.sh --root` and for a worktree's git folder; and keep-list paths and kept `cache:` folders that exist. Everywhere else only the folded spelling is compared.
- The scripts refuse to run when the path of the home folder contains `[`, `]`, `*`, `?`, `\` or a control character, because that path is used in `find` patterns.
- Every script clears `CDPATH` and stops if its own `lib.sh` cannot be loaded.
- `suggest.sh` does not open Documents, Downloads, Desktop, Movies, Music, Pictures or Public unless `--personal` is given. `--root` must be the home folder or a folder inside it, and never `~/Library` or a dot-folder. It never runs git.
- File names and arguments are printed with control characters replaced by `?`, including the Unicode ones that change text direction or start a new line. `trash.sh` refuses items with such characters in their name.
- `tests/run.sh` exercises each of these guards against a throwaway home directory.
