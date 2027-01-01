#!/bin/sh
# What the template sync says about the project's own files and settings,
# and the two things it builds after writing. Sourced by sync-templates.sh,
# whose variables these read and set.

# step_template PATH: the template workflow as this project would have it:
# runner and shell filled, and the setup step named for the project's own
# manual (scripts/ci/setup-paths.txt, "manual PATH") unless it still has
# the shipped name.
step_template() {
  st_t=$(filled_text "$(cat "$tpl/$1")" "$(workflow_runs_on "$1" "$runs_on")" "$(workflow_shell "$1" "$runs_on" "$run_shell")")
  st_m=$(awk '$1 == "manual" && NF >= 2 { sub(/\r$/, "", $2); print $2; exit }' scripts/ci/setup-paths.txt 2>/dev/null)
  if [ -n "$st_m" ] && [ "$st_m" != SETUP.md ] && ! grep -q 'name: Fail when a setup file changed without SETUP\.md' "$1"; then
    printf '%s\n' "$st_t" | sed "s#\(name: Fail when a setup file changed without \)SETUP\.md#\1$st_m#"
  else
    printf '%s\n' "$st_t"
  fi
}

# declined_steps: the step names this project said no to, one a line.
declined_steps() { sed 's/\r$//; s/^[[:space:]]*//; s/[[:space:]]*$//; /^#/d; /^$/d; /^runs-on /d' .claude/declined-steps.txt 2>/dev/null || true; }

# skipped_of PATH: "job<TAB>step" lines --apply does not carry into PATH.
skipped_of() {
  sk_t=$(step_template "$1"); sk_no=$(declined_steps)
  held_steps "$sk_t" "$(cat "$1")" "$willwrite" "$sk_no" | cut -f1,2
  [ -z "$sk_no" ] || missing_steps "$sk_t" "$(cat "$1")" | cut -f1,2 | SK_NO="$sk_no" awk -F'\t' 'BEGIN { n = split(ENVIRON["SK_NO"], a, "\n"); for (i = 1; i <= n; i++) no[a[i]] = 1 } $2 in no'
}

# report_steps: a filled workflow (ci.yml, or a plugin workflow edited here)
# is not kept whole: a named template step its copy lacks is carried in by
# step name, where its job can run it. Sets carry and page.
report_steps() {
  carry=""; page=""; rs_no=$(declined_steps)
  for p in .github/workflows/ci.yml $edited; do
    case "$p" in .github/workflows/*.yml) ;; *) continue ;; esac
    [ -f "$p" ] && [ -f "$tpl/$p" ] || continue
    [ -n "$only" ] && [ "$p" = .github/workflows/ci.yml ] && continue
    [ "$force" = yes ] && [ "$p" != .github/workflows/ci.yml ] && continue
    case "
$project_owned
" in *"
$p
"*) continue ;; esac
    c_tpl=$(step_template "$p")
    report_kept "$p" "$c_tpl"
    c_steps=$(missing_steps "$c_tpl" "$(cat "$p")")
    [ -n "$c_steps" ] || continue
    c_held=$(held_steps "$c_tpl" "$(cat "$p")" "$willwrite" "$rs_no")
    c_out=$(printf '%s\n' "$c_steps" | RS_P="$p" RS_HELD="$c_held" RS_NO="$rs_no" awk -F'\t' '
      BEGIN {
        n = split(ENVIRON["RS_HELD"], h, "\n"); for (i = 1; i <= n; i++) { split(h[i], f, "\t"); why[f[1] "\t" f[2]] = f[3] }
        n = split(ENVIRON["RS_NO"], d, "\n"); for (i = 1; i <= n; i++) no[d[i]] = 1
      }
      {
        said = "  step:     " ENVIRON["RS_P"] " job " $1 " lacks the template\047s step \"" $2 "\""
        if ($2 in no) declined++
        else if ($3 != "") print said "; placeholder, not carried"
        else if (($1 "\t" $2) in why) print said "; not carried, since it would fail there: the job needs " why[$1 "\t" $2] ". Add that and run the sync again, or decline the step for good: put its name on a line of .claude/declined-steps.txt"
        else { print said "; carried in with --apply, the rest of the file kept"; carried = 1 }
      }
      END {
        if (declined) print "  step:     " ENVIRON["RS_P"] ": " declined " template step(s) declined in .claude/declined-steps.txt, not offered"
        if (carried) print "carry"
      }')
    printf '%s\n' "$c_out" | grep -vx carry || true
    ! printf '%s\n' "$c_out" | grep -qx carry || carry="$carry $p"
  done
  rules_page_due || return 0
  page=docs/enforcement.md
  [ -f "$page" ] || echo "  rules:    $page is built with --apply, so the check of the rules table has its page"
}

# report_kept PATH TEMPLATE_TEXT: steps kept in the project's own words.
report_kept() {
  rk=$(kept_bodies "$2" "$(cat "$1")")
  [ -n "$rk" ] || return 0
  printf '%s\n' "$rk" | RK_NO="$(declined_steps)" RK_P="$1" RK_T="$tpl/$1" RK_QUICK="$(grep -c 'name: Run the quick checks side by side' "$1" "$tpl/$1" | grep -v ':0$' | head -n 1)" awk -F'\t' '
    BEGIN { n = split(ENVIRON["RK_NO"], d, "\n"); for (i = 1; i <= n; i++) no[d[i]] = 1 }
    !($2 in no) { if (!($1 in list)) order[++c] = $1; list[$1] = list[$1] (list[$1] == "" ? "" : ", ") "\"" $2 "\"" }
    END {
      for (i = 1; i <= c; i++) {
        printf "  step:     %s job %s keeps its own body for %s; the template\047s differs and is not carried over (%s).", ENVIRON["RK_P"], order[i], list[order[i]], ENVIRON["RK_T"]
        if (order[i] == "checks" && ENVIRON["RK_QUICK"] != "") printf " A check kept in its old body runs a second time beside \"Run the quick checks side by side\"; take the template\047s body to run it once."
        printf "\n"
      }
    }'
}

# rules_page_due: the rules step will be in ci.yml and its builder here.
rules_page_due() {
  [ -f scripts/rules.sh ] || case "$willwrite" in *" scripts/rules.sh "*) ;; *) return 1 ;; esac
  [ -f .claude/rules.txt ] || case "$willwrite" in *" .claude/rules.txt "*) ;; *) return 1 ;; esac
  grep -q 'rules\.sh check' .github/workflows/ci.yml 2>/dev/null || case " $carry " in *" .github/workflows/ci.yml "*) ;; *) return 1 ;; esac
  [ ! -f docs/enforcement.md ] || case "$willwrite" in *" scripts/rules.sh "*|*" .claude/rules.txt "*) ;; *) return 1 ;; esac
}

# build_rules_page: after the files are written, the page the check wants.
build_rules_page() {
  [ -n "$page" ] && [ -f scripts/rules.sh ] && grep -q 'rules\.sh check' .github/workflows/ci.yml 2>/dev/null || return 0
  sh scripts/rules.sh build >/dev/null || { echo "  rules:    sh scripts/rules.sh build failed; run it and commit the result before the pull request." ; return 0; }
  [ ! -f "$page" ] || git add -- "$page"
  for br_f in AGENTS.md CLAUDE.md; do
    ! git ls-files --error-unmatch "$br_f" >/dev/null 2>&1 || git add -- "$br_f"
  done
  echo "  rules:    built $page"
}

# rewritten PATH: whether --apply writes PATH.
rewritten() {
  case "$willwrite" in *" $1 "*) ;; *) return 1 ;; esac
  case " $refused " in *" $1 "*) return 1 ;; esac
  [ "$force" = yes ] || case " $edited " in *" $1 "*) return 1 ;; esac
}

# report_workflows: what will be true of the project's workflows once the
# sync is in: releases on every merge, unnamed steps, the queue's start of
# CI on main, and the delete check.
report_workflows() {
  # A release workflow that builds on every merge (workflow_run of CI) is
  # the project's own file; say so, and how to make it follow Deploy. The
  # plugin's own queue workflows follow CI on purpose.
  rw_own=""
  for wf_f in .github/workflows/*.yml; do
    [ -f "$wf_f" ] || continue
    case " $owned_list " in *" $wf_f "*) case " $own " in *" $wf_f "*) ;; *) continue ;; esac ;; esac
    rewritten "$wf_f" || case " $remove " in *" $wf_f "*) ;; *) rw_own="$rw_own $wf_f" ;; esac
    [ -z "$only" ] || continue
    if [ "$(per_merge_release "$(cat "$wf_f")")" = yes ]; then
      echo "  $wf_f builds a release on every merge to main (it starts on workflow_run of CI). Make it follow Deploy instead: workflow_run of Deploy plus workflow_dispatch, and list it under \"releases\" in .claude/deploy.json. How: $tpl/scripts/ci/QUEUE.md, \"Release channels follow Deploy\""
    fi
  done
  if [ -n "$rw_own" ] && { [ -f scripts/ci/step-names-check.sh ] || case "$willwrite" in *" scripts/ci/step-names-check.sh "*) true ;; *) false ;; esac; }; then
    sh "$tpl/scripts/ci/step-names-check.sh" $rw_own 2>&1 | sed -n 's/^\(\.github\/[^ ]*:[0-9]*\): .*/  warning:  \1: a step runs a script and has no name, so the step-name check fails on it. Give it a name: line./p'
  fi
  if [ -z "$only" ] && [ -f .github/workflows/ci.yml ] && { [ -f scripts/ci/merge-queue.sh ] || case "$willwrite" in *" scripts/ci/merge-queue.sh "*) true ;; *) false ;; esac; } && ! grep -v '^[[:space:]]*#' .github/workflows/ci.yml | grep -q workflow_dispatch; then
    echo "  ci.yml is yours and has no workflow_dispatch trigger: the merge queue starts CI on main after a landing and cannot without it. Add workflow_dispatch under on:."
  fi
  if [ -n "$remove" ] && { [ -f scripts/ci/delete-check.sh ] || case "$willwrite" in *" scripts/ci/delete-check.sh "*) true ;; *) false ;; esac; }; then
    echo "  deletes:  this sync removes $remove, and the delete check fails its pull request until the body has this line: Deletes: $remove, retired by the SipNShip sync"
  fi
}

# report_numbering_deploys: the numbering glob and the Vercel guard.
report_numbering_deploys() {
# Numbering: a migration glob that matches no file, while a common folder
# holds migrations, makes next-number answer 0001 and the gate refuse real
# ones. Say which line to write.
if [ -f .claude/numbering.txt ] && [ -f "$tpl/scripts/ci/numbering-lib.sh" ]; then
  . "$tpl/scripts/ci/numbering-lib.sh"
  mg=$(numbering_glob "$(cat .claude/numbering.txt)" migration)
  if [ -n "$mg" ]; then
    tracked=$(git ls-files 2>/dev/null)
    set -f; hit=$(printf '%s\n' "$tracked" | while IFS= read -r f; do case "$f" in $mg) echo y; break ;; esac; done); set +f
    guess=$(migration_glob_guess "$tracked")
    if [ -z "$hit" ] && [ -n "$guess" ] && [ "$guess" != "$mg" ]; then
      echo "  numbering: .claude/numbering.txt says migrations are \"$mg\", which matches no file; they are in \"$guess\". Change the line to: migration $guess"
    fi
  fi
fi

# Deploys: a project that deploys to Vercel with no guard builds every
# branch; one with a hand-written guard may diff HEAD^..HEAD, which drops
# the changes a skipped build held. Offer the setup either way.
if [ -f "$tpl/scripts/ci/deploy-lib.sh" ]; then
  . "$tpl/scripts/ci/deploy-lib.sh"
  vj=$(git ls-files 'vercel.json' '*/vercel.json' 2>/dev/null | head -n 1)
  vercel=no
  { [ -n "$vj" ] || [ -d .vercel ] || grep -q '"vercel"\|"next"' package.json */package.json 2>/dev/null; } && vercel=yes
  if [ "$vercel" = yes ] && [ ! -f .claude/deploy.json ]; then
    kind=none; [ -n "$vj" ] && kind=$(guard_kind "$(cat "$vj")")
    app=.; [ -n "$vj" ] && app=$(dirname "$vj")
    case "$kind" in
      handwritten) echo "  deploys:  $vj has a hand-written guard$(grep -q 'HEAD^' "$vj" && printf ' that diffs HEAD^..HEAD: when a push ends in a docs-only commit, the app changes before it are skipped and never deploy'); replace it with the plugin's guard, the same kind of setup done right: $self --apply --only deploy, then sh scripts/deploy-setup.sh guard $app. Whether it is already merged makes no difference; the setup rewrites vercel.json either way" ;;
      none) echo "  deploys:  this project deploys to Vercel with nothing keeping build CPU down; every branch builds. Run: $self --apply --only deploy, then sh scripts/deploy-setup.sh \"\" $app" ;;
    esac
  fi
fi
}

# report_variables: what the repository's variables should say now.
report_variables() {
# The queue's published state (spec 001) is on when the project says so.
if [ -f scripts/ci/merge-queue.sh ] && [ -f "$tpl/scripts/ci/publish-state.sh" ] && command -v gh >/dev/null 2>&1; then
  qps=$(gh api "repos/{owner}/{repo}/actions/variables/QUEUE_PUBLISH_STATE" --jq .value 2>/dev/null) || qps=""
  [ "$qps" = issue ] || echo "  publish:  the merge queue can keep a \"Merge queue\" issue current with what it is doing, for anyone who can see the repository: gh variable set QUEUE_PUBLISH_STATE --body issue, then pin the issue it creates. sh scripts/ci/publish-state.sh --print shows the body first."
fi
# A project with its own runners spends no hosted minutes by default: the
# scheduled drain runs on them (QUEUE_RUNS_ON, set here with --apply), and
# the runner watch is a task on their machine, not a hosted job.
case "$runs_on" in
  *self-hosted*)
    if command -v gh >/dev/null 2>&1; then
      qro=$(gh api "repos/{owner}/{repo}/actions/variables/QUEUE_RUNS_ON" --jq .value 2>/dev/null) || qro=""
      q_label=$(printf '%s' "$runs_on" | tr -d '[]' | tr ',' '\n' | sed 's/^[ \t]*//; s/[ \t]*$//' | grep -vix 'self-hosted' | head -n 1)
      case "$qro" in
        ''|ubuntu*|windows-latest|macos*)
          if [ "$apply" = yes ] && [ -n "$q_label" ] && gh variable set QUEUE_RUNS_ON --body "$q_label" >/dev/null 2>&1; then
            echo "  queue:    the scheduled drain now runs on this project's runners (QUEUE_RUNS_ON=$q_label)$([ -n "$qro" ] && echo '; it ran hosted before, a billed minute every run in a private repository')."
          else
            echo "  queue:    the scheduled drain runs on ${qro:-any self-hosted Windows runner, since QUEUE_RUNS_ON is unset} though this project's runners are ${q_label:-labeled otherwise}; run with --apply to set QUEUE_RUNS_ON=${q_label:-<label>}, or: gh variable set QUEUE_RUNS_ON --body ${q_label:-<label>}"
          fi ;;
      esac
      if [ -f .github/workflows/runner-watch.yml ] && [ -f "$tpl/scripts/ci/runner-watch-install.ps1" ]; then
        echo "  watch:    the runner watch runs on the runners' machine now, not hosted. Once, on that machine: powershell -ExecutionPolicy Bypass -File scripts\\ci\\runner-watch-install.ps1 (cron elsewhere)."
      fi
    fi ;;
esac
  report_old_runner_variable
}

# report_old_runner_variable: DEPLOY_JOBS_ON goes only once nothing reads it.
report_old_runner_variable() {
  command -v gh >/dev/null 2>&1 && gh api "repos/{owner}/{repo}/actions/variables/DEPLOY_JOBS_ON" >/dev/null 2>&1 || return 0
  ov=""
  for ov_f in .github/workflows/*.yml; do
    [ -f "$ov_f" ] || continue
    rewritten "$ov_f" && continue
    case " $remove " in *" $ov_f "*) continue ;; esac
    ! grep -v '^[[:space:]]*#' "$ov_f" | grep -q 'DEPLOY_JOBS_ON' || ov="$ov $ov_f"
  done
  if [ -n "$ov" ]; then
    echo "  deploy:   the repository variable DEPLOY_JOBS_ON is still read by$ov; without it those jobs fall back to a hosted runner. Keep it until they no longer read it."
  else
    echo "  deploy:   the repository variable DEPLOY_JOBS_ON is no longer read; Deploy's plan runs where ci.yml's jobs run. Once this sync is merged, remove it: gh variable delete DEPLOY_JOBS_ON"
  fi
}

# report_deploy_hints: what the deploy settings and old flags should say now.
report_deploy_hints() {
  # A project that still passes --deploy (gone in 0.16.0) wanted a deploy
  # after every landing: intervalMinutes 0 is that, unless another pull
  # request is green.
  if [ -f .claude/deploy.json ] && git grep -qE 'merge-queue\.sh.*--deploy|--drain-then-deploy' -- . ':(exclude)scripts/ci/merge-queue.sh' ':(exclude)scripts/ci/QUEUE.md' 2>/dev/null; then
    echo "  deploys:  files here still pass --deploy, which 0.16.0 removed; the queue deploys from state now. For a deploy after every landing (unless another pull request is green), set \"intervalMinutes\": 0 in .claude/deploy.json, and drop the flag."
  fi
  # Releases listed with no releaseOn, on a deploy after every landing.
  if [ -f .claude/deploy.json ] && grep -q '"releases"' .claude/deploy.json && ! grep -q '"releaseOn"' .claude/deploy.json && grep -qE '"intervalMinutes"[[:space:]]*:[[:space:]]*0[^0-9]' .claude/deploy.json; then
    echo "  releases: .claude/deploy.json lists release workflows with intervalMinutes 0 and no releaseOn, so the queue starts them after every landing that ships. To hold them until asked, add \"releaseOn\": \"ask\" and start them with merge-queue.sh --release."
  fi
  return 0
}
