# Lessons Learned

Things that cost time once and should not cost it twice. Each entry names what was believed, what
was true, and what to do instead. Dated, newest last.

**Not a changelog.** If it did not change how the next job gets done, it does not belong here.

---

## 2026-11-28: A check that wraps a tool must carry the tool's own error text from the start

**Believed:** when `brew info` failed for a Brewfile entry, "not found in Homebrew" was a good
enough finding, so `scripts/check-brewfile.sh` sent brew's stderr to `/dev/null`.

**True:** brew fails for different reasons that need different fixes: the entry is gone, it moved
to a cask, or it comes from a tap that has not been trusted (Homebrew 6+). Under GitHub Actions brew
also writes its errors as `::error::`, not `Error: `. Finding the tap-trust refusal for
`homebrew-ffmpeg/ffmpeg/ffmpeg` took three extra branch runs of Brew Bundle Check (PR #63), each
waiting on a macOS runner, because the first two findings had no reason in them.

**Do instead:** when a script or CI check runs another tool and reports its failure, keep that
tool's own error output in the finding from the first version: its first error line in every form
it uses (`Error: `, `::error::`), else its last line and exit code. Test the finding's text against
a stand-in that prints each form.

Lift candidate: estate

## 2026-12-27: A test pipeline that stops early hangs on GitHub's runners

**Believed:** `tr -dc 'A-Z2-7' </dev/urandom | head -c 16` is a safe way to make a random test value,
because `head` exits after 16 bytes and the signal from the broken pipe stops `tr`.

**True:** the Bats job on PR #78 sat on "Run tests" for over an hour until it was cancelled, though
it passed locally every time. The hang reproduced locally only with SIGPIPE ignored, CI passed in
a minute once the pipe was gone, and actions/runner#2684 reports that the runner ignores SIGPIPE.
`tr` then never stops reading `/dev/urandom`.

**Do instead:** in tests and CI scripts, do not pipe an endless source into a command that exits
early. Build the value in the shell (`${chars:RANDOM%32:1}` in a loop), or read a fixed amount first
(`head -c 4096 /dev/urandom | tr ...`). To reproduce the runner locally, run the test under
`bash -c 'trap "" PIPE; ...'` with a time limit.

Lift candidate: estate

## 2026-12-27: macOS deletes unpushed work left in /tmp

**Believed:** a clone in `/tmp` was a safe place for two finished commits until they could be pushed.

**True:** macOS 14 and later runs `/usr/libexec/tmp_cleaner` daily. It deletes files in `/tmp` not
read or changed for 3 days, and `/tmp` was also found emptied after a restart. The push waited, the
clone vanished, and the commits existed nowhere else. Rebuilding them took a separate job.

**Do instead:** keep a work clone outside `/tmp`. Where a sandbox allows nowhere else, save the
commits the same day: `git bundle create FILE main..BRANCH`, with FILE outside `/tmp`, for example
in the repository's ignored `temp/` folder.

Lift candidate: estate
