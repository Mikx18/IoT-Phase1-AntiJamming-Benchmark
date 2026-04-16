function manifestTable = generate_phase1_seen_pool()
% generate_phase1_seen_pool
% Orchestrates the Phase-1 seen-jammer raw pool generation cell by cell.
%
% IMPORTANT:
% - This script uses phase1_focus_benchmark_full as the stable backbone.
% - It generates validated per-cell sessions and archives them into
%   Phase1_FinalDataset\Seen_Pool_Raw.
% - It stamps intended jammer/ISR metadata in the frozen config manifest.
% - It does NOT by itself synthesize MTI/BNI/CSI waveform families unless
%   you later plug in a jammer post-processing/export hook.
%
% First run recommendation:
%   keep maxCellsToRun = 1
% so only MTI @ 0 dB is generated first.

    %% -----------------------------
    % User-editable controls
    %% -----------------------------
    datasetRoot = 'C:\Users\user\OneDrive\Yeungnam University\Papers-Yeungnam\3. Information Fusion (FOCUS)\Dataset';
    csrdRoot    = fullfile(datasetRoot, 'ChangShuoRadioData');
    finalRoot   = fullfile(datasetRoot, 'Phase1_FinalDataset');

    maxCellsToRun = Inf;      % FIRST RUN: keep at 1. Later change to Inf or 15.
    startCellIdx  = 1;      % Resume support: keep 1 unless restarting mid-batch.
    baseSeed      = 31000;  % Distinct generation seed base for seen-pool cells.

    scenariosPerCell      = 50;   % 50 scenarios
    framesPerScenario     = 4;    % 4 frames per scenario
    targetFramesPerCell   = 200;  % 50 x 4 = 200 mixtures per cell

    runMode = 'backbone_only';    % Honest label: stable backbone generation only

    %% -----------------------------
    % Derived paths
    %% -----------------------------
    seenRawRoot      = fullfile(finalRoot, 'Seen_Pool_Raw');
    configsRoot      = fullfile(finalRoot, 'configs');
    manifestsRoot    = fullfile(finalRoot, 'manifests');
    reportsRoot      = fullfile(finalRoot, 'validation_reports');
    csrdOutputRoot   = fullfile(csrdRoot, 'csrd_simulation_output');

    ensureFolder(finalRoot);
    ensureFolder(seenRawRoot);
    ensureFolder(configsRoot);
    ensureFolder(manifestsRoot);
    ensureFolder(reportsRoot);

    %% -----------------------------
    % Add CSRD path
    %% -----------------------------
    cd(csrdRoot);
    addpath(genpath(csrdRoot));
    rehash;

    fprintf('\nCSRD root: %s\n', csrdRoot);
    fprintf('Final dataset root: %s\n', finalRoot);

    if isempty(which('csrd.SimulationRunner')) || isempty(which('phase1_focus_benchmark_full'))
        error(['Could not resolve csrd.SimulationRunner or phase1_focus_benchmark_full. ' ...
               'Check MATLAB path before running this script.']);
    end

    if isempty(which('validate_phase1_dataset'))
        error(['Could not resolve validate_phase1_dataset. ' ...
               'Put that function on the MATLAB path before running this script.']);
    end

    %% -----------------------------
    % Define seen-jammer cells
    %% -----------------------------
    seenJammers = {'MTI','BNI','CSI'};
    isrSet      = [0 2 4 6 8];

    cells = struct('idx', {}, 'jammer', {}, 'isr_dB', {}, 'cellName', {}, ...
                   'seed', {}, 'numScenarios', {}, 'numFramesPerScenario', {}, ...
                   'targetFrames', {});

    c = 0;
    for j = 1:numel(seenJammers)
        for i = 1:numel(isrSet)
            c = c + 1;
            cells(c).idx = c;
            cells(c).jammer = seenJammers{j};
            cells(c).isr_dB = isrSet(i);
            cells(c).cellName = sprintf('%s_ISR_%02ddB', seenJammers{j}, isrSet(i));
            cells(c).seed = baseSeed + c - 1;
            cells(c).numScenarios = scenariosPerCell;
            cells(c).numFramesPerScenario = framesPerScenario;
            cells(c).targetFrames = targetFramesPerCell;
        end
    end

    %% -----------------------------
    % Manifest initialization
    %% -----------------------------
    manifestRows = {};
    manifestCsvPath = fullfile(manifestsRoot, 'seen_pool_manifest.csv');

    fprintf('\nPlanned seen-pool cells:\n');
    for k = 1:numel(cells)
        fprintf('  %2d | %-12s | target=%d | seed=%d\n', ...
            cells(k).idx, cells(k).cellName, cells(k).targetFrames, cells(k).seed);
    end
    fprintf('\n');

    %% -----------------------------
    % Main loop
    %% -----------------------------
    executed = 0;

    for k = startCellIdx:numel(cells)
        if executed >= maxCellsToRun
            break;
        end

        cellInfo = cells(k);
        cellRoot = fullfile(seenRawRoot, cellInfo.cellName);
        ensureFolder(cellRoot);

        doneFlag = fullfile(cellRoot, 'DONE.ok');
        if isfile(doneFlag)
            fprintf('Skipping %s (already marked complete).\n', cellInfo.cellName);
            continue;
        end

        fprintf('\n====================================================\n');
        fprintf('Generating cell %d/%d: %s\n', k, numel(cells), cellInfo.cellName);
        fprintf('====================================================\n');

        % Snapshot existing session folders before run
        beforeSessions = dir(fullfile(csrdOutputRoot, 'session_*'));

        % Build backbone config
        cfg = phase1_focus_benchmark_full;
        cfg.Runner.NumScenarios = cellInfo.numScenarios;
        cfg.Factories.Scenario.Global.NumFramesPerScenario = cellInfo.numFramesPerScenario;
        cfg.Runner.RandomSeed = cellInfo.seed;

        % Helpful labels for the run
        cfg.Runner.Data.OutputDirectory = sprintf('SeenRaw_%s', cellInfo.cellName);
        cfg.Log.Name = sprintf('SeenRaw_%s', cellInfo.cellName);

        % Stamp explicit metadata for manifest/reproducibility
        if ~isfield(cfg, 'Metadata') || ~isstruct(cfg.Metadata)
            cfg.Metadata = struct();
        end
        cfg.Metadata.SplitName = 'Seen_Pool_Raw';
        cfg.Metadata.BatchName = 'Seen_Pool_Raw';
        cfg.Metadata.CellName  = cellInfo.cellName;
        cfg.Metadata.JammerLabel = cellInfo.jammer;
        cfg.Metadata.ISR_dB = cellInfo.isr_dB;
        cfg.Metadata.TargetFrames = cellInfo.targetFrames;
        cfg.Metadata.GenerationSeed = cellInfo.seed;
        cfg.Metadata.RunMode = runMode;
        cfg.Metadata.Note = ['Backbone-only generation. Jammer waveform family and final ' ...
                             '(s, j, x_jam) export must be handled by a later post-processing hook.'];

        % Freeze this exact config
        frozenCfgPath = fullfile(configsRoot, sprintf('cfg_%s.mat', cellInfo.cellName));
        save(frozenCfgPath, 'cfg');

        % Run generation
        tStart = tic;
        runner = csrd.SimulationRunner('RunnerConfig', cfg.Runner);
        runner.FactoryConfigs = cfg.Factories;
        runner(1,1);
        elapsedSec = toc(tStart);

        % Detect the session folder that was just created
        afterSessions = dir(fullfile(csrdOutputRoot, 'session_*'));
        sessionPath = detectNewSessionFolder(csrdOutputRoot, beforeSessions, afterSessions);

        if isempty(sessionPath) || ~isfolder(sessionPath)
            error('Could not detect the newly created CSRD session folder for %s.', cellInfo.cellName);
        end

        % Validate that session
        valSummary = validate_phase1_dataset(sessionPath);

        % Hard gate: the cell must contain exactly 200 valid frames
        if valSummary.failed_files ~= 0 || ...
           valSummary.bad_length ~= 0 || ...
           valSummary.nan_frames ~= 0 || ...
           valSummary.missing_annotation ~= 0 || ...
           valSummary.bad_sample_rate ~= 0 || ...
           valSummary.bad_tx_frame_len ~= 0 || ...
           valSummary.total_frames ~= cellInfo.targetFrames
            error(['Validation failed for %s. ' ...
                   'Inspect session and validation report before proceeding.'], cellInfo.cellName);
        end

        % Archive the whole session under Seen_Pool_Raw\cellName\
        [~, sessionName] = fileparts(sessionPath);
        archivePath = fullfile(cellRoot, sessionName);

        if isfolder(archivePath)
            error('Archive path already exists: %s', archivePath);
        end

        copyfile(sessionPath, archivePath);

        % Copy readable validation report to central reports folder too
        srcTxt = fullfile(sessionPath, 'validation_summary.txt');
        dstTxt = fullfile(reportsRoot, sprintf('validation_%s.txt', cellInfo.cellName));
        if isfile(srcTxt)
            copyfile(srcTxt, dstTxt);
        end

        % Write a simple cell manifest text file
        cellManifestPath = fullfile(cellRoot, 'cell_manifest.txt');
        fid = fopen(cellManifestPath, 'w');
        fprintf(fid, 'CellName           : %s\n', cellInfo.cellName);
        fprintf(fid, 'JammerLabel        : %s\n', cellInfo.jammer);
        fprintf(fid, 'ISR_dB             : %d\n', cellInfo.isr_dB);
        fprintf(fid, 'RunMode            : %s\n', runMode);
        fprintf(fid, 'RandomSeed         : %d\n', cellInfo.seed);
        fprintf(fid, 'NumScenarios       : %d\n', cellInfo.numScenarios);
        fprintf(fid, 'FramesPerScenario  : %d\n', cellInfo.numFramesPerScenario);
        fprintf(fid, 'TargetFrames       : %d\n', cellInfo.targetFrames);
        fprintf(fid, 'SessionPath        : %s\n', sessionPath);
        fprintf(fid, 'ArchivePath        : %s\n', archivePath);
        fprintf(fid, 'ElapsedSeconds     : %.2f\n', elapsedSec);
        fprintf(fid, 'ValidationFrames   : %d\n', valSummary.total_frames);
        fclose(fid);

        % Mark complete
        fid = fopen(doneFlag, 'w');
        fprintf(fid, 'OK\n');
        fclose(fid);

        % Append manifest row
        manifestRows(end+1, :) = { ...
            cellInfo.idx, ...
            cellInfo.cellName, ...
            cellInfo.jammer, ...
            cellInfo.isr_dB, ...
            cellInfo.targetFrames, ...
            valSummary.total_frames, ...
            cellInfo.seed, ...
            elapsedSec, ...
            sessionPath, ...
            archivePath, ...
            'PASS'}; %#ok<AGROW>

        manifestTable = cell2table(manifestRows, ...
            'VariableNames', {'CellIdx','CellName','Jammer','ISR_dB','TargetFrames', ...
                              'ValidatedFrames','Seed','ElapsedSec','SessionPath', ...
                              'ArchivePath','Status'});
        writetable(manifestTable, manifestCsvPath);

        fprintf('PASS: %s archived to %s\n', cellInfo.cellName, archivePath);
        executed = executed + 1;
    end

    if ~exist('manifestTable', 'var')
        manifestTable = table();
    end

    fprintf('\nDone. Cells executed this run: %d\n', executed);
    if ~isempty(manifestTable)
        disp(manifestTable);
    end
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
        % If multiple appear, choose the newest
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

    % Fallback: choose latest folder by modification time
    if isempty(afterSessions)
        return;
    end

    [~, idx] = max([afterSessions.datenum]);
    sessionPath = fullfile(csrdOutputRoot, afterSessions(idx).name);
end