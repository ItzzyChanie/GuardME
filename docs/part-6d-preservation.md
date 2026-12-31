# Part 6D preservation and recovery record

The owner accepted foreground integration on 31 December 2026. The accepted Part 6C parent is `aaff98fad87923fcb4c4dad283ae7b6f9024c2b9`. The local Part 6D development branch retains the sequence through `f3fd4e1`. The public snapshot uses the accepted parent directly to keep intermediate development records, historical signing arguments and unsanitized drafts out of GitHub.

## Independent preservation checks

The original checkout remains separate. The December 30 audit was run in verification mode with Git optional locks disabled. It compared HEAD, index, binary patches, status, untracked and ignored inventories, and file contents. Original status was 27 unstaged modified, 23 untracked, zero staged. All 50 matched the recovery inventory. The expected difference from December 26 is the later local 6C.0 voice assessment. It is present in the December 30 archive. No new archive was needed.

|Private archive|Bytes|Regular members|SHA-256|
|---|---:|---:|---|
|26 December 2026|47,009,505|269|3900a1911102aa6986761abb669508f7430964eee05d84c359eb35d120794150|
|30 December 2026|42,434,660|271|719d1c17fcce892f27fc726d173bc697cc3267d1ddf42a2df25f1d7dd2f2fc9a|

Both gzip streams were read to completion and member contents hashed. The second archive contains 255 worktree files, comprising 186 tracked, 23 untracked and 46 included ignored files, plus 16 audit records. The remaining generated caches are outside the recovery payload. Keep those archives private. They contain material that must not be published.

The 27 mixed edits cover Android build and manifest changes, native SMS, history, wake and monitoring behavior, Flutter settings, routing and SOS interfaces, and regression tests. The 23 untracked files include earlier reports, model and license files, native speech and service experiments, detector and enrollment tests, a logo copy, Safe Arrivals sources and tests, and an unintegrated internet alert proposal. Existing recovery commit `7da8f57` preserves the earlier experimental source subset. It is not a parent of this publication. The archives cover additional files outside that commit.

## Recovery boundaries

- For accepted source, use the official tag `part-6d-foreground-integration-accepted` in a separate checkout. Verify its parent against the Part 6C baseline and record the commit and tree IDs. Restore private provider configuration only through the owner's existing local process.
- For an experiment, verify the archive checksum and compare the selected member with its inventory in a separate private directory. Do not unpack over the working checkout. Review dependencies, permissions and behavior against the [Part 6E inventory](part-6e-handoff.md) before proposing any recovery.
- The Android app, enrollment and encrypted records are separate from source backup. GitHub cannot restore the five personal acoustic references. No app storage was read out for publication. Detector tests and reference control code contain synthetic inputs only.
- The production release excludes temporary one-use drills. The Android replay harness is test-only, tied to a historical build, and must remain isolated. Its signing tool prompts for the local keystore password. Credentials and APKs are excluded.
- A remote update can change reported branch divergence. The original checkout may continue to show all 50 pending files. Do not synchronize it to resolve this display.
