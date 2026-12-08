% paths from environment variables (BIDS_ROOT, MLPROJ_ROOT, BIDS_RAW_ROOT; see README)
mlproj_root = getenv('MLPROJ_ROOT');
bids_root = getenv('BIDS_ROOT');
bids_raw_root = getenv('BIDS_RAW_ROOT');

%% CONN batch script - Phase 2
% Author: Alireza Shahbabaie 
%
% Data must be in BIDS format, preprocessed with fMRIPrep 24.1.1,
% output space MNI152NLin6Asym res-02.
%
% Before running:
%   1. Merge the run-level confounds into the 27-regressor file
%      (notebook 01_1_merge_confounds_OLM.ipynb).
%   2. Gunzip the GM/WM/CSF probseg maps: CONN needs .nii, not .nii.gz
%      find <fmriprep> -name "*label-*_probseg.nii.gz" -exec gunzip -k {} \;
%   3. Check the ROI masks are unzipped and on the 91x109x91 grid.
%
% Fresh start
clear
clc
 
%% Paths
addpath /usr/local/MATLAB/MATLAB_TOOLBOX/conn-master
addpath /usr/local/MATLAB/MATLAB_TOOLBOX/spm12
 
Project       = 'MeMoSLAP';
root_fmriprep = fullfile(bids_root, 'derivatives/fmriprep');
root_conn     = fullfile(bids_root, 'derivatives/Conn_script_based');
 
% ROI mask FOLDERS (not files). Verify these before running.
mask_dir_seed = fullfile(bids_raw_root, 'derivatives/Conn_script_based/masks');
mask_dir_olm  = fullfile(mlproj_root, 'derivatives/rois/LgtBase/masks/OLM_ROIs_funcspace');
 
% Optional: restrict to the analysis sample. Leave empty to use every subject on disk.
participants_file = fullfile(bids_root, 'code/participants_ml_P1_final.csv');
 
batch.Setup.RT = 1;   % confirm against the BOLD json RepetitionTime
 

timeseries_filter_name = '_task-resting_dir-AP_merg_desc-confounds_timeseries.tsv';
struct_filter_name = '_acq-mprage_space-MNI152NLin6Asym_res-02_desc-preproc_T1w.nii.gz';
func_filter_name   = '_task-resting_dir-AP*_space-MNI152NLin6Asym_res-02_desc-preproc_bold.nii.gz';
GM_filter_name     = '_acq-mprage_space-MNI152NLin6Asym_res-02_label-GM_probseg.nii';
WM_filter_name     = '_acq-mprage_space-MNI152NLin6Asym_res-02_label-WM_probseg.nii';
CSF_filter_name    = '_acq-mprage_space-MNI152NLin6Asym_res-02_label-CSF_probseg.nii'; 
ses_1 = 'ses-1';
ses_2 = 'ses-2';
 
if ~exist(root_fmriprep, 'dir')
    error('fmriprep directory not found: %s', root_fmriprep);
end
if ~exist(root_conn, 'dir')
    mkdir(root_conn);
end
 
% run on all participants
batch.filename = fullfile(root_conn, 'conn_rsfmri_denoising_phase2.mat');
% for a test run on one subject, use this line instead:
%batch.filename = fullfile(root_conn, 'conn_test_1subject.mat');

%% ROI definitions
% Edge extraction reads ROIs by name. OLM confirmatory set:
% 3 tissue (per subject) + 1 seed (OTC) + 9 OLM = 13.
roi_def = {
  % name           type        file
  'Grey Matter',  'subject',  ''
  'White Matter', 'subject',  ''
  'CSF',          'subject',  ''
  'OTC',          'shared',   fullfile(mask_dir_seed, 'resampled_rOTC_res-02.nii')
  % --- OLM overlap ROIs (L > Baseline), numbered as in the source folder ---
  'rSPL',         'shared',   fullfile(mask_dir_olm,  'ROI_01_R_Superior_Parietal_Lobule.nii')
  'rParHipG',     'shared',   fullfile(mask_dir_olm,  'ROI_02_R_Parahippocampal_Gyrus.nii')
  'rTFC',         'shared',   fullfile(mask_dir_olm,  'ROI_03_R_Temporal_Fusiform_Cortex.nii')
  'rTOFC',        'shared',   fullfile(mask_dir_olm,  'ROI_04_R_Temporal_Occipital_Fusiform_Cortex.nii')
  'rLOC',         'shared',   fullfile(mask_dir_olm,  'ROI_05_R_Lateral_Occipital_Cortex.nii')
  'rOFG',         'shared',   fullfile(mask_dir_olm,  'ROI_06_R_Occipital_Fusiform_Gyrus.nii')
  'lSPL',         'shared',   fullfile(mask_dir_olm,  'ROI_07_L_Superior_Parietal_Lobule.nii')
  'lTOFC',        'shared',   fullfile(mask_dir_olm,  'ROI_08_L_Temporal_Occipital_Fusiform_Cortex.nii')
  'lLOC',         'shared',   fullfile(mask_dir_olm,  'ROI_09_L_Lateral_Occipital_Cortex.nii')
};
n_roi = size(roi_def, 1);
 
% Stop now if a mask is missing, rather than three hours into the batch.
missing = {};
for r = 1:n_roi
    if strcmp(roi_def{r,2}, 'shared') && ~exist(roi_def{r,3}, 'file')
        missing{end+1} = sprintf('  %-14s %s', roi_def{r,1}, roi_def{r,3}); %#ok<SAGROW>
    end
end
if ~isempty(missing)
    fprintf('\nFiles present in the mask folders:\n');
    for d = {mask_dir_seed, mask_dir_olm}
        fprintf('\n%s\n', d{1});
        if exist(d{1}, 'dir')
            f = dir(fullfile(d{1}, '*.nii'));
            if isempty(f)
                fprintf('   (no .nii files - are they still gzipped?)\n');
            else
                fprintf('   %s\n', f.name);
            end
        else
            fprintf('   FOLDER DOES NOT EXIST\n');
        end
    end
    error('Missing ROI masks:\n%s', strjoin(missing, '\n'));
end
fprintf('%d ROIs defined, all %d shared masks found\n', ...
    n_roi, sum(strcmp(roi_def(:,2), 'shared')));
 
%% Collect files
list_sub = dir(fullfile(root_fmriprep, 'sub-*'));
list_sub = list_sub([list_sub.isdir]);
 
% Restrict to the analysis sample if a participants file is given
if ~isempty(participants_file) && exist(participants_file, 'file')
    T_part  = readtable(participants_file, 'FileType', 'text');
    keep_id = strtrim(string(T_part{:,1}));
    keep    = ismember(string({list_sub.name}), keep_id);
    fprintf('participants file: keeping %d of %d subjects on disk\n', sum(keep), numel(list_sub));
    list_sub = list_sub(keep);
else
    fprintf('no participants file used: taking all %d subjects on disk\n', numel(list_sub));
end
n_sub = numel(list_sub);
sub_names = {list_sub.name};
 
d = dir(fullfile(root_fmriprep,'**',['sub*',struct_filter_name]));
anat_path = sort(fullfile({d.folder},{d.name}));
d = dir(fullfile(root_fmriprep,'**',['sub*',GM_filter_name]));
gm_path   = sort(fullfile({d.folder},{d.name}));
d = dir(fullfile(root_fmriprep,'**',['sub*',WM_filter_name]));
wm_path   = sort(fullfile({d.folder},{d.name}));
d = dir(fullfile(root_fmriprep,'**',['sub*',CSF_filter_name]));
csf_path  = sort(fullfile({d.folder},{d.name}));
d = dir(fullfile(root_fmriprep,'**',['sub*',timeseries_filter_name]));
cov_path  = sort(fullfile({d.folder},{d.name}));
 
d1 = dir(fullfile(root_fmriprep,'**',['sub*',ses_1,'*',func_filter_name]));
d2 = dir(fullfile(root_fmriprep,'**',['sub*',ses_2,'*',func_filter_name]));
d  = [d1; d2];
func_path = sort(fullfile({d.folder},{d.name}));
 
% Keep only files belonging to the subjects we are analysing
in_sample = @(paths) paths(cellfun(@(p) any(contains(p, sub_names)), paths));
anat_path = in_sample(anat_path);
gm_path   = in_sample(gm_path);
wm_path   = in_sample(wm_path);
csf_path  = in_sample(csf_path);
cov_path  = in_sample(cov_path);
func_path = in_sample(func_path);
 
%% Basic parameters
batch.Setup.isnew      = 1;
batch.Setup.done       = 1;
%%batch.Setup.outputfiles(2) = 1; for testonly
batch.Setup.nsubjects  = n_sub;
batch.Setup.nsessions  = 2;
batch.Setup.overwrite  = 1;
%%batch.Setup.analyses = [1 2];    % for creating denoised nii files for
%%each session each subject
batch.Setup.analyses = 1; 
batch.Setup.structurals = cell(1, n_sub);
batch.Setup.functionals = cell(1, n_sub);
 
covariate_names = {'Global', 'csf', 'Motion', 'white_matter'};
batch.Setup.covariates.names = covariate_names;
batch.Setup.covariates.files = cell(1, numel(covariate_names));
for c = 1:numel(covariate_names)
    batch.Setup.covariates.files{c} = cell(1, n_sub);
end
 
batch.Setup.rois.names          = roi_def(:,1)';
batch.Setup.rois.dimensions     = num2cell(ones(1, n_roi));
batch.Setup.rois.multiplelabels = 0;
batch.Setup.rois.files          = cell(1, n_roi);
for r = 1:n_roi
    batch.Setup.rois.files{r} = cell(1, n_sub);
end
 
temp_dir = fullfile(root_conn, 'temp_covariates_phase2');
if ~exist(temp_dir, 'dir')
    mkdir(temp_dir);
end
 
%% Completeness checks
fprintf('\n--- file counts ---\n');
fprintf('subjects            : %d\n', n_sub);
fprintf('anatomical          : %d\n', numel(anat_path));
fprintf('grey matter         : %d\n', numel(gm_path));
fprintf('white matter        : %d\n', numel(wm_path));
fprintf('csf                 : %d\n', numel(csf_path));
fprintf('functional          : %d\n', numel(func_path));
fprintf('merged confounds    : %d  (expect %d = %d subjects x 2 sessions)\n', ...
    numel(cov_path), n_sub*2, n_sub);
 
if numel(anat_path) ~= n_sub, disp('WARNING anatomical count does not match subjects'); end
if numel(gm_path)   ~= n_sub, disp('WARNING grey matter count does not match subjects'); end
if numel(wm_path)   ~= n_sub, disp('WARNING white matter count does not match subjects'); end
if numel(csf_path)  ~= n_sub, disp('WARNING csf count does not match subjects'); end
if numel(cov_path)  ~= n_sub*2
    disp('WARNING merged confound count is not 2 per subject - run notebook 01_1 first');
end
 
for sub_idx = 1:n_sub
    sid = sub_names{sub_idx};
    if sum(contains(cov_path, sid)) ~= 2
        warning('Subject %s does not have 2 merged confound files', sid);
    end
end
 
%% Process each subject
durations = cell(1, n_sub);   % filled per subject, used after the loop
motion_n  = nan(1, n_sub);    % motion column count per subject, checked later
 
for sub_idx = 1:n_sub
    subject_id = sub_names{sub_idx};
 
    anat_path_subj = anat_path(contains(anat_path, subject_id));
    gm_path_subj   = gm_path(contains(gm_path,   subject_id));
    wm_path_subj   = wm_path(contains(wm_path,   subject_id));
    csf_path_subj  = csf_path(contains(csf_path, subject_id));
 
    func_path_subj_ses_1 = func_path(contains(func_path, subject_id) & contains(func_path, ses_1));
    func_path_subj_ses_2 = func_path(contains(func_path, subject_id) & contains(func_path, ses_2));
 
    cov_path_subj = cov_path(contains(cov_path, subject_id));
 
    % Split the merged confound file into one CSV per regressor group
    [motion_indices, motion_csv_files] = get_indices_and_write_csv(Project, cov_path_subj, subject_id, 'motion',       temp_dir);
    [~,              csf_csv_files]    = get_indices_and_write_csv(Project, cov_path_subj, subject_id, 'csf',          temp_dir);
    [~,              global_csv_files] = get_indices_and_write_csv(Project, cov_path_subj, subject_id, 'global',       temp_dir);
    [~,              wm_csv_files]     = get_indices_and_write_csv(Project, cov_path_subj, subject_id, 'white_matter', temp_dir);
 
    % Structural and functional
    batch.Setup.structurals{sub_idx} = {anat_path_subj};
    batch.Setup.functionals{sub_idx} = {func_path_subj_ses_1, func_path_subj_ses_2};
 
    % Covariate files
    for nses = 1:numel(global_csv_files)
        batch.Setup.covariates.files{1}{sub_idx}{nses} = global_csv_files{nses};
        batch.Setup.covariates.files{2}{sub_idx}{nses} = csf_csv_files{nses};
        batch.Setup.covariates.files{3}{sub_idx}{nses} = motion_csv_files{nses};
        batch.Setup.covariates.files{4}{sub_idx}{nses} = wm_csv_files{nses};
    end
 
    % ROI files: tissue maps per subject, masks shared across subjects
    for r = 1:n_roi
        switch roi_def{r,2}
            case 'subject'
                switch roi_def{r,1}
                    case 'Grey Matter',  batch.Setup.rois.files{r}{sub_idx} = gm_path_subj;
                    case 'White Matter', batch.Setup.rois.files{r}{sub_idx} = wm_path_subj;
                    case 'CSF',          batch.Setup.rois.files{r}{sub_idx} = csf_path_subj;
                end
            case 'shared'
                batch.Setup.rois.files{r}{sub_idx} = roi_def{r,3};
        end
    end
 
    % Session durations for this subject, from the confound table length
    motion_n(sub_idx) = numel(motion_indices.ses_1.indices);
    dur = nan(1, batch.Setup.nsessions);
    for nses = 1:batch.Setup.nsessions
        ses_field = sprintf('ses_%d', nses);        % ses_1 / ses_2
        if isfield(motion_indices, ses_field) && ~isnan(motion_indices.(ses_field).table_length)
            dur(nses) = batch.Setup.RT * motion_indices.(ses_field).table_length;
        else
            warning('%s %s: no table length, duration set to Inf', subject_id, ses_field);
            dur(nses) = Inf;
        end
    end
    durations{sub_idx} = dur;
end
 
%% Conditions (built once, after the subject loop)
batch.Setup.conditions.names = {'rest_ses1', 'rest_ses2'};
batch.Setup.conditions.onsets    = {cell(1,n_sub), cell(1,n_sub)};
batch.Setup.conditions.durations = {cell(1,n_sub), cell(1,n_sub)};
for sub_idx = 1:n_sub
    d = durations{sub_idx};
    batch.Setup.conditions.onsets{1}{sub_idx}    = {0,  []};
    batch.Setup.conditions.durations{1}{sub_idx} = {d(1), []};
    batch.Setup.conditions.onsets{2}{sub_idx}    = {[], 0};
    batch.Setup.conditions.durations{2}{sub_idx} = {[], d(2)};
end
 
% Motion column count must be identical across subjects
if numel(unique(motion_n(~isnan(motion_n)))) > 1
    error('Motion regressor count differs between subjects: %s', mat2str(unique(motion_n)));
end
n_motion = motion_n(1);
fprintf('\nmotion regressors per subject: %d\n', n_motion);
 
batch.Setup.covariates.indices = {{1}, {1}, {1:n_motion}, {1}};
batch.Setup.covariates.dimensions = {1, 1, n_motion, 1};
 
%% Denoising
batch.Denoising.done       = 1;
batch.Denoising.overwrite  = 1;
batch.Denoising.filter     = [0.01 Inf];
batch.Denoising.detrending = 1;
batch.Denoising.confounds.names      = batch.Setup.covariates.names;
batch.Denoising.confounds.dimensions = {1, 1, n_motion, 1};
batch.Denoising.confounds.deriv      = {0, 0, 1, 0};   % motion: +derivatives
batch.Denoising.confounds.power      = {0, 0, 2, 0};   % motion: +squares
 
if ~isequal(batch.Setup.covariates.dimensions{3}, batch.Denoising.confounds.dimensions{3})
    error('Motion dimensions mismatch! Setup: %d vs Denoising: %d', ...
        batch.Setup.covariates.dimensions{3}, batch.Denoising.confounds.dimensions{3});
end
 
disp('--- Denoising configuration ---');
disp(batch.Denoising);
disp('Confounds:');
disp(batch.Denoising.confounds);
 
%% Verify covariates
disp('--- Covariates ---');
for c = 1:numel(batch.Denoising.confounds.names)
    fprintf('%d (%s): dim %s, deriv %d, power %d\n', c, ...
        batch.Denoising.confounds.names{c}, ...
        mat2str(batch.Denoising.confounds.dimensions{c}), ...
        batch.Denoising.confounds.deriv{c}, ...
        batch.Denoising.confounds.power{c});
    for s = 1:min(3, n_sub)
        if numel(batch.Setup.covariates.files) >= c && ...
           numel(batch.Setup.covariates.files{c}) >= s && ...
           ~isempty(batch.Setup.covariates.files{c}{s})
            fprintf('   subject %d file exists: %d\n', s, ...
                exist(batch.Setup.covariates.files{c}{s}{1}, 'file'));
        end
    end
end
 
%% Analysis
batch.Analysis.done       = 1;
batch.Analysis.overwrite  = 1;
batch.Analysis.measure    = 1;       % correlation
batch.Analysis.type       = 'all';
batch.Analysis.sources    = {'OTC'};
batch.Analysis.save       = 1;
batch.Analysis.keep       = 1;
batch.Analysis.gui        = 0;       % no prompts: this is a 76-subject batch
batch.Analysis.gui_prompt = 0;
batch.Analysis.name       = 'SBC_MeMoSLAP_rest_phase2';
batch.Analysis.weight     = 2;       % Fisher-transformed r
batch.Analysis.modulation = 0;
batch.Analysis.symmetric  = 1;
batch.Analysis.scale      = 1;
 
%% Save and run
batch_file = batch.filename;
save(batch_file, 'batch');
 
disp('--- Analysis configuration ---');
fprintf('type    : %s\n', batch.Analysis.type);
fprintf('sources : %s\n', strjoin(batch.Analysis.sources, ', '));
fprintf('ROIs    : %d\n', n_roi);
fprintf('subjects: %d\n', n_sub);
fprintf('saving  : %s\n', batch_file);
 
% One call: Setup, Denoising and Analysis all have done = 1, so CONN runs
% them in order. Calling twice would redo setup and denoising from scratch.
global CONN_gui
if isempty(CONN_gui) || ~isfield(CONN_gui,'isjava')
    CONN_gui.isjava     = false;
    CONN_gui.parse_html = {'',''};
end

conn_batch(batch);
 
fprintf('\ndone. temp covariate CSVs kept in:\n  %s\n', temp_dir);
 
%% Functions
function [indices, csv_files] = get_indices_and_write_csv(Project, cov_path, subject_id, covariate_column, temp_dir)
% Split a merged confound file into one CSV per regressor group, per session.
    if strcmp(Project, 'VerFlu')
        sessions = {'ses-01', 'ses-02'};
    else
        sessions = {'ses-1', 'ses-2'};
    end
 
    indices   = struct();
    csv_files = cell(1, numel(sessions));
 
    for i = 1:numel(sessions)
        ses       = sessions{i};
        ses_field = strrep(ses, '-', '_');
        hit       = cov_path(contains(cov_path, ses));
 
        if isempty(hit) || ~exist(hit{1}, 'file')
            warning('%s %s: merged confound file not found', subject_id, ses);
            indices.(ses_field).indices      = [];
            indices.(ses_field).names        = {};
            indices.(ses_field).nan_or_inf   = [];
            indices.(ses_field).table_length = NaN;
            csv_files{i} = '';
            continue
        end
 
        T        = readtable(hit{1}, 'FileType', 'text', 'Delimiter', '\t');
        colnames = T.Properties.VariableNames;
 
        % Select the columns for this regressor group.
        % Base motion only: derivatives and powers are added by CONN
        % (Denoising.confounds.deriv / .power), not taken from the file.
        if strcmp(covariate_column, 'motion')
            is_cov = startsWith(colnames, 'trans') | startsWith(colnames, 'rot');
        else
            is_cov = startsWith(colnames, covariate_column);
        end
        drop        = contains(colnames, 'derivative') | contains(colnames, 'power');
        select_cols = is_cov & ~drop;
        idx         = find(select_cols);
 
        if isempty(idx)
            warning('%s %s: no columns matched "%s"', subject_id, ses, covariate_column);
        end
 
        csv_filename = fullfile(temp_dir, sprintf('%s_%s_%s.csv', subject_id, ses, covariate_column));
        writetable(T(:, idx), csv_filename);
        csv_files{i} = csv_filename;
 
        % Flag NaN or Inf, which CONN cannot take
        nan_or_inf = false(1, numel(idx));
        for j = 1:numel(idx)
            col = table2array(T(:, idx(j)));
            nan_or_inf(j) = any(isnan(col)) || any(isinf(col));
        end
        if any(nan_or_inf)
            fprintf('%s %s: WARNING NaN or Inf in: %s\n', subject_id, ses, ...
                strjoin(colnames(idx(nan_or_inf)), ', '));
        end
 
        indices.(ses_field).indices      = idx;
        indices.(ses_field).names        = colnames(idx);
        indices.(ses_field).nan_or_inf   = nan_or_inf;
        indices.(ses_field).table_length = height(T);
    end
end