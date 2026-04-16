function manifestTable = generate_phase1_swi_reservoir()
% generate_phase1_swi_reservoir
% Generates the Phase-1 SWI adaptation reservoir.
%
% Locked target:
%   900 mixtures total
%   4 frames/scenario
%   => 225 scenarios
%
% Output:
%   Phase1_FinalDataset\SWI_Reservoir_Raw\SWI_Reservoir\session_...
%
% Notes:
% - Uses the validated benchmark backbone.
% - Archives the full session.
% - Validates the session automatically.
% - Freezes the config and writes manifests.
%
% IMPORTANT:
% This is still backbone-driven generation with SWI labeling/manifesting.
% If you later add a richer jammer export hook, keep the same split and seed.

    %% user settings
    datasetRoot = 'C:\Users\user\OneDrive\Yeungnam University\Papers-Yeungnam\3. Information Fusion (FOCUS)\Dataset';
    csrdRoot    = fullfile(datasetRoot, 'ChangShuoRadioData');
    finalRoot   = fullfile(datasetRoot, 'Phase1_FinalDataset');

    reservoirSeed        = 51000;
    scenariosToGenerate  = 225;   % 225 x 4 = 900
    framesPerScenario    = 4;
    targetFrames         = 900;
    overwriteExisting    = false;

    runMode = 'backbone_only';

    %% paths
    reservoirRoot  = fullfile(finalRoot, 'SWI_Reservoir_Raw');
    configsRoot    = fullfile(finalRoot, 'configs');
    manifestsRoot  = fullfile(finalRoot, 'manifests');
    reportsRoot    = fullfile(finalRoot, 'validation_reports');
    csrdOutputRoot = fullfile(csrdRoot, 'csrd_simulation_output');

    ensureFolder(reservoirRoot);
    ensureFolder(configsRoot);
    ensureFolder(manifestsRoot);
    ensureFolder(reportsRoot);

    archiveRoot = fullfile(reservoirRoot, 'SWI_Reservoir');
    doneFlag    = fullfile(archiveRoot, 'DONE.ok');

    if isfile(doneFlag) && ~overwriteExisting
        fprintf('SWI reservoir already marked complete. Skipping.\n');
        manifestCsvPath = fullfile(manifestsRoot, 'swi_reservoir_manifest.csv');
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

    fprintf('\nGenerating SWI adaptation reservoir\n');
    fprintf('Target scenarios : %d\n', scenariosToGenerate);
    fprintf('Frames/scenario  : %d\n', framesPerScenario);
    fprintf('Target frames    : %d\n', targetFrames);
    fprintf('Seed             : %d\n\n', reservoirSeed);

    %% snapshot existing sessions
    beforeSessions = dir(fullfile(csrdOutputRoot, 'session_*'));

    %% build config
    cfg = phase1_focus_benchmark_full;
    cfg.Runner.NumScenarios = scenariosToGenerate;
    cfg.Factories.Scenario.Global.NumFramesPerScenario = framesPerScenario;
    cfg.Runner.RandomSeed = reservoirSeed;
    cfg.Runner.Data.OutputDirectory = 'SWI_Reservoir_Raw';
    cfg.Log.Name = 'SWI_Reservoir_Raw';

    if ~isfield(cfg, 'Metadata') || ~isstruct(cfg.Metadata)
        cfg.Metadata = struct();
    end
    cfg.Metadata.SplitName       = 'SWI_Reservoir_Raw';
    cfg.Metadata.BatchName       = 'SWI_Reservoir_Raw';
    cfg.Metadata.CellName        = 'SWI_Reservoir';
    cfg.Metadata.JammerLabel     = 'SWI';
    cfg.Metadata.TargetFrames    = targetFrames;
    cfg.Metadata.GenerationSeed  = reservoirSeed;
    cfg.Metadata.RunMode         = runMode;
    cfg.Metadata.PoolType        = 'AdaptationReservoir';
    cfg.Metadata.Note = ['Backbone-only generation. Final SWI semantic export ' ...
                         'or aligned (s,j,x_jam) export may require later post-processing.'];

    frozenCfgPath = fullfile(configsRoot, 'cfg_SWI_Reservoir.mat');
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
        error('Could not detect the newly created CSRD session folder for SWI reservoir.');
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
        error('Validation failed for SWI reservoir.');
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
    dstTxt = fullfile(reportsRoot, 'validation_SWI_Reservoir.txt');
    if isfile(srcTxt)
        copyfile(srcTxt, dstTxt);
    end

    %% local manifest txt
    manifestTxt = fullfile(archiveRoot, 'reservoir_manifest.txt');
    fid = fopen(manifestTxt, 'w');
    fprintf(fid, 'CellName           : SWI_Reservoir\n');
    fprintf(fid, 'JammerLabel        : SWI\n');
    fprintf(fid, 'PoolType           : AdaptationReservoir\n');
    fprintf(fid, 'RunMode            : %s\n', runMode);
    fprintf(fid, 'RandomSeed         : %d\n', reservoirSeed);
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
        'SWI_Reservoir', 'SWI', 'AdaptationReservoir', reservoirSeed, ...
        scenariosToGenerate, framesPerScenario, targetFrames, ...
        valSummary.total_files, valSummary.total_frames, ...
        elapsedSec, sessionPath, archivePath, 'PASS'}, ...
        'VariableNames', {'CellName','Jammer','PoolType','Seed','NumScenarios', ...
                          'FramesPerScenario','TargetFrames','ValidatedFiles', ...
                          'ValidatedFrames','ElapsedSec','SessionPath', ...
                          'ArchivePath','Status'});

    manifestCsvPath = fullfile(manifestsRoot, 'swi_reservoir_manifest.csv');
    writetable(manifestTable, manifestCsvPath);

    fprintf('PASS: SWI reservoir archived to %s\n', archivePath);
    disp(manifestTable);
end

function ensureFolder(p)
    if ~isfolder(p)
        mkdir(p);
    end
end

function sessionPath = detectNewSessionFolder(csrdOutputRoot, beforeSessions, afterSessions)
    sessionPath = '';

    beforeNames = {beforeSessions.name};
    afterNames  = {afterSessions.name};

    newNames = setdiff(afterNames, beforeNames);

    if ~isempty(newNames)
        newestDatenum = -inf;
        newestName = '';
        for i = 1:numel(newNames)
            d = dir(fullfile(csrdOutputRoot, newNames{i}));
            if ~isempty(d) && d.datenum > newestDatenum
                newestDatenum = d.datenum;
                newestName = newNames{i};
            end
        end
        if ~isempty(newestName)
            sessionPath = fullfile(csrdOutputRoot, newestName);
            return;
        end
    end

    if isempty(afterSessions)
        return;
    end

    [~, idx] = max([afterSessions.datenum]);
    sessionPath = fullfile(csrdOutputRoot, afterSessions(idx).name);
end