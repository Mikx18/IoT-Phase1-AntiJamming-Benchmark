function manifestTable = generate_phase1_swi_testbank()
% generate_phase1_swi_testbank
% Generates the Phase-1 fixed SWI test bank.
%
% Locked target:
%   100 mixtures total
%   4 frames/scenario
%   => 25 scenarios
%
% Output:
%   Phase1_FinalDataset\SWI_TestBank_Raw\SWI_TestBank\session_...
%
% Notes:
% - Uses the validated benchmark backbone.
% - Archives the full session.
% - Validates the session automatically.
% - Freezes the config and writes manifests.
% - This bank is meant to remain fixed across all runs.

    %% user settings
    datasetRoot = 'C:\Users\user\OneDrive\Yeungnam University\Papers-Yeungnam\3. Information Fusion (FOCUS)\Dataset';
    csrdRoot    = fullfile(datasetRoot, 'ChangShuoRadioData');
    finalRoot   = fullfile(datasetRoot, 'Phase1_FinalDataset');

    testBankSeed         = 52000;
    scenariosToGenerate  = 25;    % 25 x 4 = 100
    framesPerScenario    = 4;
    targetFrames         = 100;
    overwriteExisting    = false;

    runMode = 'backbone_only';

    %% paths
    testBankRoot   = fullfile(finalRoot, 'SWI_TestBank_Raw');
    configsRoot    = fullfile(finalRoot, 'configs');
    manifestsRoot  = fullfile(finalRoot, 'manifests');
    reportsRoot    = fullfile(finalRoot, 'validation_reports');
    csrdOutputRoot = fullfile(csrdRoot, 'csrd_simulation_output');

    ensureFolder(testBankRoot);
    ensureFolder(configsRoot);
    ensureFolder(manifestsRoot);
    ensureFolder(reportsRoot);

    archiveRoot = fullfile(testBankRoot, 'SWI_TestBank');
    doneFlag    = fullfile(archiveRoot, 'DONE.ok');

    if isfile(doneFlag) && ~overwriteExisting
        fprintf('SWI test bank already marked complete. Skipping.\n');
        manifestCsvPath = fullfile(manifestsRoot, 'swi_testbank_manifest.csv');
        if isfile(manifestCsvPath)
            manifestTable = readtable(manifestCsvPath);
        else
            manifestTable = table();
        end
        return;
    end

    if overwriteExisting && isfolder(archiveRoot)
        rmdir(archiveRoot, 's');
    end
    ensureFolder(archiveRoot);

    %% add path
    cd(csrdRoot);
    addpath(genpath(csrdRoot));
    rehash;

    if isempty(which('csrd.SimulationRunner')) || isempty(which('phase1_focus_benchmark_full'))
        error('Could not resolve csrd.SimulationRunner or phase1_focus_benchmark_full.');
    end

    if isempty(which('validate_phase1_dataset'))
        error('Could not resolve validate_phase1_dataset.');
    end

fprintf('\nGenerating SWI fixed test bank\n');
fprintf('Target scenarios : %d\n', scenariosToGenerate);
fprintf('Frames/scenario  : %d\n', framesPerScenario);
fprintf('Target frames    : %d\n', targetFrames);
fprintf('Seed             : %d\n\n', testBankSeed);

%% clear stale live CSRD session folders before this run
staleSessions = dir(fullfile(csrdOutputRoot, 'session_*'));
for ii = 1:numel(staleSessions)
    stalePath = fullfile(staleSessions(ii).folder, staleSessions(ii).name);
    if isfolder(stalePath)
        fprintf('Removing stale live session folder: %s\n', stalePath);
        try
    if isfolder(stalePath)
        [ok, msg] = rmdir(stalePath, 's');
        if ~ok
            warning('Could not remove stale session folder: %s\n%s', stalePath, msg);
        end
    end
catch ME
    warning('Could not remove stale session folder: %s\n%s', stalePath, ME.message);
end
    end
end

%% snapshot existing sessions after cleanup
beforeSessions = dir(fullfile(csrdOutputRoot, 'session_*'));

    %% build config
    cfg = phase1_focus_benchmark_full;
    cfg.Runner.NumScenarios = scenariosToGenerate;
    cfg.Factories.Scenario.Global.NumFramesPerScenario = framesPerScenario;
    cfg.Runner.RandomSeed = testBankSeed;
    cfg.Runner.Data.OutputDirectory = 'SWI_TestBank_Raw';
    cfg.Log.Name = 'SWI_TestBank_Raw';

    if ~isfield(cfg, 'Metadata') || ~isstruct(cfg.Metadata)
        cfg.Metadata = struct();
    end
    cfg.Metadata.SplitName       = 'SWI_TestBank_Raw';
    cfg.Metadata.BatchName       = 'SWI_TestBank_Raw';
    cfg.Metadata.CellName        = 'SWI_TestBank';
    cfg.Metadata.JammerLabel     = 'SWI';
    cfg.Metadata.TargetFrames    = targetFrames;
    cfg.Metadata.GenerationSeed  = testBankSeed;
    cfg.Metadata.RunMode         = runMode;
    cfg.Metadata.PoolType        = 'FixedTestBank';
    cfg.Metadata.Note = ['Backbone-only generation. Final SWI semantic export ' ...
                         'or aligned (s,j,x_jam) export may require later post-processing.'];

    frozenCfgPath = fullfile(configsRoot, 'cfg_SWI_TestBank.mat');
    save(frozenCfgPath, 'cfg');

    %% run
    tStart = tic;
    runner = csrd.SimulationRunner('RunnerConfig', cfg.Runner);
    runner.FactoryConfigs = cfg.Factories;
    runner(1,1);
    elapsedSec = toc(tStart);

    %% detect session
    afterSessions = dir(fullfile(csrdOutputRoot, 'session_*'));
    sessionPath = detectNewSessionFolder(csrdOutputRoot, beforeSessions, afterSessions);

    if isempty(sessionPath) || ~isfolder(sessionPath)
        error('Could not detect the newly created CSRD session folder for SWI test bank.');
    end

    %% validate
    valSummary = validate_phase1_dataset(sessionPath);

    if valSummary.failed_files ~= 0 || ...
       valSummary.bad_length ~= 0 || ...
       valSummary.nan_frames ~= 0 || ...
       valSummary.missing_annotation ~= 0 || ...
       valSummary.bad_sample_rate ~= 0 || ...
       valSummary.bad_tx_frame_len ~= 0 || ...
       valSummary.total_files ~= scenariosToGenerate || ...
       valSummary.total_frames ~= targetFrames
        error('Validation failed for SWI test bank.');
    end

    %% archive
    [~, sessionName] = fileparts(sessionPath);
    archivePath = fullfile(archiveRoot, sessionName);

    if isfolder(archivePath)
        error('Archive path already exists: %s', archivePath);
    end
    copyfile(sessionPath, archivePath);

    %% reports
    srcTxt = fullfile(sessionPath, 'validation_summary.txt');
    dstTxt = fullfile(reportsRoot, 'validation_SWI_TestBank.txt');
    if isfile(srcTxt)
        copyfile(srcTxt, dstTxt);
    end

    %% local manifest txt
    manifestTxt = fullfile(archiveRoot, 'testbank_manifest.txt');
    fid = fopen(manifestTxt, 'w');
    fprintf(fid, 'CellName           : SWI_TestBank\n');
    fprintf(fid, 'JammerLabel        : SWI\n');
    fprintf(fid, 'PoolType           : FixedTestBank\n');
    fprintf(fid, 'RunMode            : %s\n', runMode);
    fprintf(fid, 'RandomSeed         : %d\n', testBankSeed);
    fprintf(fid, 'NumScenarios       : %d\n', scenariosToGenerate);
    fprintf(fid, 'FramesPerScenario  : %d\n', framesPerScenario);
    fprintf(fid, 'TargetFrames       : %d\n', targetFrames);
    fprintf(fid, 'SessionPath        : %s\n', sessionPath);
    fprintf(fid, 'ArchivePath        : %s\n', archivePath);
    fprintf(fid, 'ElapsedSeconds     : %.2f\n', elapsedSec);
    fprintf(fid, 'ValidatedFiles     : %d\n', valSummary.total_files);
    fprintf(fid, 'ValidatedFrames    : %d\n', valSummary.total_frames);
    fclose(fid);

    %% done flag
    fid = fopen(doneFlag, 'w');
    fprintf(fid, 'OK\n');
    fclose(fid);

    %% csv manifest
    manifestTable = cell2table({ ...
        'SWI_TestBank', 'SWI', 'FixedTestBank', testBankSeed, ...
        scenariosToGenerate, framesPerScenario, targetFrames, ...
        valSummary.total_files, valSummary.total_frames, ...
        elapsedSec, sessionPath, archivePath, 'PASS'}, ...
        'VariableNames', {'CellName','Jammer','PoolType','Seed','NumScenarios', ...
                          'FramesPerScenario','TargetFrames','ValidatedFiles', ...
                          'ValidatedFrames','ElapsedSec','SessionPath', ...
                          'ArchivePath','Status'});

    manifestCsvPath = fullfile(manifestsRoot, 'swi_testbank_manifest.csv');
    writetable(manifestTable, manifestCsvPath);

    fprintf('PASS: SWI test bank archived to %s\n', archivePath);
    disp(manifestTable);
end

function ensureFolder(p)
    if ~isfolder(p)
        mkdir(p);
    end
end

function sessionPath = detectNewSessionFolder(csrdOutputRoot, beforeSessions, afterSessions)
    sessionPath = '';

    % keep only real directories
    if ~isempty(beforeSessions)
        beforeSessions = beforeSessions([beforeSessions.isdir]);
        beforeSessions = beforeSessions(~ismember({beforeSessions.name}, {'.','..'}));
    end

    if ~isempty(afterSessions)
        afterSessions = afterSessions([afterSessions.isdir]);
        afterSessions = afterSessions(~ismember({afterSessions.name}, {'.','..'}));
    end

    beforeNames = {beforeSessions.name};
    afterNames  = {afterSessions.name};

    newNames = setdiff(afterNames, beforeNames);

    % If a truly new folder appeared, choose the newest among those names
    if ~isempty(newNames)
        newestDatenum = -inf;
        newestName = '';

        for i = 1:numel(newNames)
            idx = find(strcmp(afterNames, newNames{i}), 1, 'last');
            if ~isempty(idx)
                thisDatenum = afterSessions(idx).datenum;
                if thisDatenum > newestDatenum
                    newestDatenum = thisDatenum;
                    newestName = newNames{i};
                end
            end
        end

        if ~isempty(newestName)
            sessionPath = fullfile(csrdOutputRoot, newestName);
            return;
        end
    end

    % Fallback: choose the newest available session folder
    if isempty(afterSessions)
        return;
    end

    [~, idx] = max([afterSessions.datenum]);
    sessionPath = fullfile(csrdOutputRoot, afterSessions(idx).name);
end