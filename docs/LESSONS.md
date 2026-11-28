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
