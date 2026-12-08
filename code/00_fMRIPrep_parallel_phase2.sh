#!/bin/bash
# Runs several subjects concurrently. Safe to re-run: finished subjects are skipped.

set -u

# ---------------------------------------------------------------- config
# Point BIDS_ROOT at your BIDS dataset (the folder with sub-*/ and code/)
# before running, for example:
#   export BIDS_ROOT=/path/to/BIDS_active
bidsdir="${BIDS_ROOT:?set BIDS_ROOT to your BIDS dataset directory}"
dataset_dir="$(dirname "$bidsdir")"
outputdir="$bidsdir/derivatives/fmriprep"
workdir="$dataset_dir/work_phase2"
logdir="$bidsdir/code/logs"
license_file="${FreeSurfer_Dir:-/usr/local/freesurfer}/license.txt"
participants_file="$bidsdir/code/participants_fmriprep.csv"

PARALLEL_JOBS=3        # subjects at once. RAM is the limit, not cores: ~10-16 GB each.
CPUS_PER_JOB=8         # PARALLEL_JOBS * CPUS_PER_JOB should stay under your core count
FORCE=0                # 1 = re-run subjects that already finished

# ---------------------------------------------------------------- guards
for f in "$license_file" "$participants_file" "$bidsdir/dataset_description.json" \
         "$bidsdir/code/bids_filter.json"; do
    [ -f "$f" ] || { echo "MISSING: $f"; exit 1; }
done
# a bind-mount of a non-existent file makes Docker create a DIRECTORY there,
# and FreeSurfer then dies hours later with an unrelated error
[ -d "$license_file" ] && { echo "$license_file is a directory, not a file"; exit 1; }
command -v docker >/dev/null || { echo "docker not on PATH"; exit 1; }

mkdir -p "$workdir" "$outputdir" "$logdir"

# ---------------------------------------------------------------- subject list
mapfile -t all_pids < <(tail -n +2 "$participants_file" | cut -d',' -f1 | grep -v '^$')
[ "${#all_pids[@]}" -gt 0 ] || { echo "no subjects parsed from $participants_file"; exit 1; }

pids=()
skipped=0
for pid in "${all_pids[@]}"; do
    if [ "$FORCE" -eq 0 ] && [ -f "$outputdir/$pid.html" ]; then
        skipped=$((skipped+1))
    else
        pids+=("$pid")
    fi
done

echo "=============================================================="
echo "  in list      : ${#all_pids[@]}"
echo "  already done : $skipped   (report exists; set FORCE=1 to redo)"
echo "  to run       : ${#pids[@]}"
echo "  concurrency  : $PARALLEL_JOBS jobs x $CPUS_PER_JOB cpus"
echo "  free space   : $(df -h "$dataset_dir" | awk 'NR==2{print $4}') on $dataset_dir"
echo "  free RAM     : $(free -g | awk 'NR==2{print $7}') GB"
echo "  logs         : $logdir"
echo "=============================================================="
[ "${#pids[@]}" -eq 0 ] && { echo "nothing to do"; exit 0; }

# ---------------------------------------------------------------- worker
run_one() {
    local pid="$1"
    local log="$logdir/${pid}.log"
    local t0=$SECONDS
    echo "[$(date +%H:%M:%S)] start  $pid"

    docker run --rm \
        -v "$bidsdir:/data" \
        -v "$outputdir:/out" \
        -v "$license_file:/usr/local/freesurfer/license.txt" \
        -v "$workdir:/work" \
        nipreps/fmriprep:24.1.1 \
        /data /out participant \
        --participant-label "$pid" \
        --fs-license-file /usr/local/freesurfer/license.txt \
        --bids-filter-file /data/code/bids_filter.json \
        --skip_bids_validation \
        --no-submm-recon \
        --bold2anat-dof 12 \
        --skull-strip-t1w force \
        --n-cpus "$CPUS_PER_JOB" \
        --omp-nthreads "$CPUS_PER_JOB" \
        --work-dir /work \
        --output-spaces MNI152NLin6Asym MNI152NLin6Asym:res-02 \
        > "$log" 2>&1

    local rc=$?
    local mins=$(( (SECONDS - t0) / 60 ))
    if [ $rc -eq 0 ]; then
        echo "[$(date +%H:%M:%S)] DONE   $pid  (${mins} min)"
    else
        echo "[$(date +%H:%M:%S)] FAILED $pid  (rc=$rc, ${mins} min)  see $log"
    fi
    return $rc
}
export -f run_one
export bidsdir outputdir workdir logdir license_file CPUS_PER_JOB

# ---------------------------------------------------------------- run
printf '%s\n' "${pids[@]}" \
  | xargs -P "$PARALLEL_JOBS" -I{} bash -c 'run_one "$@"' _ {}

# ---------------------------------------------------------------- summary
echo ""
echo "=============================================================="
ok=0; bad=()
for pid in "${all_pids[@]}"; do
    if [ -f "$outputdir/$pid.html" ]; then ok=$((ok+1)); else bad+=("$pid"); fi
done
echo "  finished (report written): $ok / ${#all_pids[@]}"
if [ "${#bad[@]}" -gt 0 ]; then
    echo "  no report:"
    printf '    %s\n' "${bad[@]}"
    echo ""
    echo "  grep -l 'Error\|Traceback' $logdir/*.log"
fi
echo "=============================================================="
echo ""
echo "Before trusting the outputs, open one report and confirm:"
echo "  - the SDC section says PEPOLAR, not phase-difference"
echo "  - filenames carry space-MNI152NLin6Asym_res-02"
echo "  - run-01 and run-02 are both present, in both sessions"
echo ""
echo "The work directory can be deleted once you are satisfied:"
echo "  du -sh $workdir"
