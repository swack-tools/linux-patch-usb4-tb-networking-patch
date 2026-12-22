# Preparing a Linux RFC for human review

This repository stores a draft. No email has been sent. The [mail-formatted patch](patches/0001-thunderbolt-budget-for-two-dma-paths.patch) targets Linux v7.4 at `87b69755cfd30f028f8f8822a7f1ea88036f7d88`. The all-zero envelope ID avoids implying that a local preparation commit exists in upstream history.

## Before submission

- Review [the kernel submission process](https://docs.kernel.org/process/submitting-patches.html), [tool-generated contributions](https://github.com/torvalds/linux/blob/v7.4/Documentation/process/generated-content.rst) and [coding assistant guidance](https://github.com/torvalds/linux/blob/v7.4/Documentation/process/coding-assistants.rst). Understand and take responsibility for every line. Retain and update the description of tool assistance.
- Check [linux-usb](https://lore.kernel.org/linux-usb/) and the Thunderbolt maintainer tree for overlapping work. Rebase on the current appropriate kernel branch, rerun the tests there and record the actual base commit.
- Review the trade-off with maintainers. Is `baMaxHI` an appropriate ceiling for the combined reservation? Can the host's maximum port number safely bound AUX demand, including MST? Should the extra reserve be conditional on actual shared paths? Does a static reservation affect PCIe admission or mixed traffic?
- Run the [hardware matrix](benchmarks/README.md) with the exact RFC. Identify any untested combinations explicitly. The observed issue is a performance imbalance. The existing policy intentionally leaves a minimum for a second path. No introducing regression commit has been established, so the draft omits `Fixes:` and stable backport requests.
- The repository handle and GitHub noreply address are draft metadata. Use your own name and reachable email in the Linux checkout. Review the [Developer Certificate of Origin](https://developercertificate.org/) and add your own sign-off only if you can certify it. A Git signature on this project is separate from kernel DCO sign-off.

## Generate a local preview

Run these commands in the Linux checkout with the single reviewed commit at HEAD. A human contributor must perform the identity and sign-off step. Inspect the author and edit the message during the amend.

```sh
git var GIT_AUTHOR_IDENT
git show --stat HEAD
git diff --check HEAD^ HEAD
# Only after personal review and DCO certification
git commit --amend --reset-author --signoff
preview=$(mktemp -d)
git format-patch -1 --base=HEAD^ --subject-prefix="RFC PATCH" -o "$preview"
```

`git am` discards commentary below the three-dash separator. Restore the RFC questions and updated validation notes from the draft in the generated email between that separator and the diffstat. Keep benchmark results for the prototype and mainline clearly distinguished. Review all public metadata, including addresses, logs and local paths.

```sh
scripts/checkpatch.pl --strict "$preview"/*.patch
scripts/get_maintainer.pl "$preview"/*.patch
```

The v7.4 [MAINTAINERS](https://github.com/torvalds/linux/blob/v7.4/MAINTAINERS) entry for `drivers/thunderbolt/` identified Andreas Noever, Mika Westerberg, Yehezkel Bernat and `linux-usb@vger.kernel.org`. Refresh recipients before sending. The draft touches the Thunderbolt core and its tests. If the network driver changes, recalculate the recipients for that patch too.

For an optional local preview, set `MAINTAINER` to a verified recipient, add the other reviewers from the refreshed list and keep `--dry-run` in place.

```sh
git send-email --dry-run --to="${MAINTAINER:?set a verified recipient}" \
    --cc=linux-usb@vger.kernel.org "$preview"/*.patch
```

Stop here for a final human review. Only the kernel patch belongs in the submission. The Ubuntu diff, benchmark CSV and helper script are supporting material.
