# SmellBenchPipeline

SmellBenchPipeline looks for **performance problems in new commits** of a Java project. The project it watches is called the SUT (system under test). The default is **byte-buddy**, and you can add any other Java repo (see [Adding a new repo](#adding-a-new-repo)).

For each new SUT commit, it:

1. finds the **methods that changed** (added, modified or deleted)
2. asks an **LLM** whether each method matches one of **17 known performance smells**, such as redundant computation
3. for smelly methods only, asks an LLM to **write a JMH benchmark**
4. **runs** the benchmarks and **compares** them with the best previous score

Benchmarks are only created where a problem is likely, which keeps the pipeline fast and cheap.

```
SUT commit ─► detect ─► collect ─► smells (LLM) ─► filter ─► matrix (LLM writes benchmarks) ─► runbench
                                                      │
                                                 clean methods are skipped
```

---

## Requirements

- **JDK 21**: the AST tool in `libs/` is built for Java 21. Benchmarks are still compiled for Java 17.
- **Python 3.12** with `pip install -r smell-checker/requirements.txt`
- **Git Bash** (on Windows) or any Linux shell
- A **`.env`** file in the project root. It holds your keys and must never be committed:
  ```
  LLM_API_KEY=...    LLM_ENDPOINT=...    LLM_MODEL=...      # smell checker
  BENCH_API_KEY=...  BENCH_ENDPOINT=...  BENCH_MODEL=...    # benchmark generation
  ```

## Setup (once)

```bash
git clone https://github.com/raphw/byte-buddy sut/raphw/byte-buddy   # the default SUT (raphw/byte-buddy)
source sut.env                                                 # loads the SUT config + shortcuts
```

Run `source sut.env` again in every new terminal. It loads the short commands below.

## Adding a new repo

Each repo is named `owner/repo` (as on GitHub) and has its own config file, `suts/<owner>/<repo>.env`, and its own data folders. `addsut` creates all of it:

```bash
addsut https://github.com/someone/my-project      # clone into sut/someone/my-project + write suts/someone/my-project.env
SUT=someone/my-project source sut.env             # switch to it (a repo name works when only one owner has it: SUT=gson)
suts                                              # list repos; * = the loaded one
```

`addsut` detects the build tool (Maven or Gradle), the main branch, the source folder and the package name.
If the repo has several modules, it stops and lists them; rerun it with the one holding the main code:
`addsut <url> --module <dir>`. Open the generated `suts/<name>.env` once to check the values.

Results never mix: each repo uses `data/<name>/`, `benchmarks/<name>/` and `bench-reports/<name>/`.

---

## Running the pipeline

Run the steps in order. Each one reads the previous step's output from `pipeline-output/<sut>/`.

| Step | Shortcut | What it does | Output |
|---|---|---|---|
| 1 | `detect` | Lists methods changed in the SUT's last commit (HEAD~1..HEAD) | `pipeline-output/<sut>/*_methods.txt` |
| 2 | `collect` | Extracts the source code of those methods | `applicability-targets.json` |
| 3 | `smells` | Asks the LLM which smells apply | `applicability-results.json` |
| 4 | `filter` | Splits methods into smelly / clean | `smelly_methods.txt`, `clean_methods.txt` |
| 5 | `matrix` | Generates benchmarks for smelly methods and updates the coverage matrix | `data/<sut>/coverage-matrix.csv`, `benchmarks/<sut>/` |
| 6 | `runbench` | Runs the JMH benchmarks and compares them with the best score | `data/<sut>/best-result.json`, `bench-reports/<sut>/` |

```bash
detect
collect
MAX_METHODS=2 MAX_TEMPLATES=2 smells    # limits LLM calls (methods × smells)
filter
matrix
RUN_AMBER=0 runbench                    # every benchmark in the coverage matrix
RUN_AMBER=0 runbench ClassLoadingStrategyBenchmark_opened   # just one
```

**Help:** `pipehelp` lists every shortcut. `<shortcut> -h` (e.g. `runbench -h`) shows a script's options and examples.

### Other useful commands

| Shortcut | What it does |
|---|---|
| `suts` | Lists the configured repos (`*` = loaded one) |
| `addsut <git-url> [--module <dir>]` | Adds a new repo (clone + config) |
| `commits [N]` | Lists the last N SUT commits that changed code |
| `go <hash>` | Checks out that SUT commit, to test the pipeline on it |
| `latest` | Goes back to the newest SUT commit |
| `genbench <Class.java> '<method(Args)>'` | Generates one benchmark by hand |
| `validate <Benchmark.java> '<method(Args)>'` | Checks that a benchmark really calls the method |
| `lookup '<package.Class.method(Args)>'` | Shows which benchmark covers a method |

### Main options

| Variable | Used by | Meaning |
|---|---|---|
| `MAX_METHODS`, `MAX_TEMPLATES` | `smells` | Check only the first N methods / smells (`all` = everything) |
| `TEMPLATES=F4,F11` | `smells` | Check only these smell families |
| `RUN_AMBER` | `runbench` | `0` = plain JMH, `1` = AMBER (needs the AMBER service running) |
| `JMH_FORKS`, `JMH_MEASURE_ITER` | `runbench` | JMH settings. They must match the stored baseline, or the result is skipped as `CONFIG_MISMATCH` |
| `CONFIG_OVERRIDE=1` | `runbench` | Accept new JMH settings and start a new baseline |

---

## How results are judged

- `data/<sut>/best-result.json` keeps the **best score of each benchmark** and the **SUT commit** it was measured on (`sut_commit_id`).
- Every run is compared with that baseline using a statistical test (bootstrap). The verdict is **faster**, **slower** or **no change**.
- Each run also writes an **HTML dashboard** to `bench-reports/<sut>/standard/` (or `amber/`).

---

## CI/CD (GitHub Actions)

`.github/workflows/build.yml` runs the whole pipeline on GitHub when the **SUT's repository** gets a push, not this one. The SUT's fork (e.g. `Abdel505/byte-buddy`) has a small caller workflow that runs `build.yml` on each push to its `master`, for exactly the pushed commit. The caller to copy is in the comment at the top of `build.yml`. A push to this pipeline repo does **not** start a run. You can still start one by hand here: **Actions → Run workflow**, and type the SUT in **sut** as `owner/repo` (any committed `suts/<owner>/<repo>.env`).

| Job | Steps |
|---|---|
| 1. `pipeline` | detect → collect → smells → filter → matrix (with `MAX_METHODS` / `MAX_TEMPLATES` = 2 by default) |
| 2. `benchmarks` | runs the benchmark of the **first coverage-matrix entry** with plain JMH, then commits the results |

When CI finishes, a bot commits the results, with `[skip ci]` in the message so the commit doesn't start another run:
`data/<sut>/coverage-matrix.csv`, `data/<sut>/best-result.json`, `benchmarks/<sut>/`, `bench-reports/<sut>/`, `pipeline-output/<sut>/` (`<sut>` = `owner/repo`).
- **Run started by the SUT fork:** to the fork's `smellbench-results` branch (the fork's token cannot push here). The next run restores the baseline from that branch first.
- **Manual run in this repo:** to this repo's branch, as before.

You can browse them directly on GitHub.

Keys are stored as **repository secrets**, never in the code.

> **Before you push:** the bot may have pushed new results since your last pull. Always run
> `git fetch && git rebase origin/main`, then `git push`.

> **Note:** GitHub's machines are shared, so their benchmark scores can vary between runs. For scores you can trust, run the `benchmarks` job on your own machine (a self-hosted runner).

---

## Project layout

| Path | What it contains |
|---|---|
| `scripts/` | The pipeline steps (`.sh`) plus shared helpers in `scripts/lib/` |
| `smell-checker/` | The LLM smell checker and the 17 smell families (`generalized_templates.json`) |
| `tools/` | Config guard, bootstrap comparison and dashboard generator |
| `libs/` | Tool jars: AST generator, Chat2Benchmark, JMH / AMBER |
| `suts/` | One config file per repo (`<owner>/<repo>.env`): URL, branch, modules, build command |
| `benchmarks/<sut>/` | **All generated benchmarks** (tracked). They're copied into the SUT before each run |
| `data/<sut>/` | `coverage-matrix.csv` (method → benchmark) and `best-result.json` (baselines) |
| `bench-reports/<sut>/` | Dashboards and statistics for each run |
| `pipeline-output/<sut>/` | Files passed between steps, per SUT |
| `sut/` | The SUT clones, one folder per repo (not tracked) |
| `sut.env`, `shortcuts.env` | Loads the chosen SUT config + the shortcut commands |
| `scripts/tests/` | Tests for the scripts: `bash scripts/tests/run_all.sh` |
| `.github/workflows/build.yml` | The CI pipeline |
