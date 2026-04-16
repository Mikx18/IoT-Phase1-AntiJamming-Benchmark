function summaryTable = split_phase1_seen_pool()
% split_phase1_seen_pool
% Splits Seen_Pool_Raw into Seen_Train and Seen_Val at SCENARIO-FILE level.
%
% Expected per cell:
%   50 scenario .mat files in raw
%   40 scenario files -> train  (160 frames)
%   10 scenario files -> val    (40 frames)
%
% Assumes the raw structure created by generate_phase1_seen_pool:
%   Seen_Pool_Raw/<CellName>/session_.../scenarios/*.mat
%   Seen_Pool_Raw/<CellName>/session_.../annotations/*_annotation.json
%
% Output structure:
%   Seen_Train/<CellName>/session_split/scenarios/*.mat
%   Seen_Train/<CellName>/session_split/annotations/*.json
%   Seen_Val/<CellName>/session_split/scenarios/*.mat
%   Seen_Val/<CellName>/session_split/annotations/*.json

    %% -----------------------------
    % User settings
    %% -----------------------------
    datasetRoot = 'C:\Users\user\OneDrive\Yeungnam University\Papers-Yeungnam\3. Information Fusion (FOCUS)\Dataset';
    finalRoot   = fullfile(datasetRoot, 'Phase1_FinalDataset');

    splitSeedBase = 41000;   % Keep fixed. This freezes the train/val split.
    expectedRawScenarioFilesPerCell = 50;
    trainScenarioFilesPerCell = 40;
    valScenarioFilesPerCell   = 10;
    framesPerScenario         = 4;

    overwriteExisting = false; % Keep false unless you intentionally want to rebuild split folders.

    %% -----------------------------
    % Paths
    %% -----------------------------
    seenRawRoot   = fullfile(finalRoot, 'Seen_Pool_Raw');
    seenTrainRoot = fullfile(finalRoot, 'Seen_Train');
    seenValRoot   = fullfile(finalRoot, 'Seen_Val');
    manifestsRoot = fullfile(finalRoot, 'manifests');
    reportsRoot   = fullfile(finalRoot, 'validation_reports');

    ensureFolder(seenTrainRoot);
    ensureFolder(seenValRoot);
    ensureFolder(manifestsRoot);
    ensureFolder(reportsRoot);

    if isempty(which('validate_phase1_dataset'))
        error(['Could not resolve validate_phase1_dataset. ' ...
               'Make sure it is on the MATLAB path before running this script.']);
    end

    %% -----------------------------
    % Expected cells
    %% -----------------------------
    jammers = {'MTI','BNI','CSI'};
    isrSet  = [0 2 4 6 8];

    cellNames = {};
    for j = 1:numel(jammers)
        for i = 1:numel(isrSet)
            cellNames{end+1,1} = sprintf('%s_ISR_%02ddB', jammers{j}, isrSet(i)); %#ok<AGROW>
        end
    end

    %% -----------------------------
    % Global manifests
    %% -----------------------------
    summaryRows = {};
    assignRows  = {};

    summaryCsvPath = fullfile(manifestsRoot, 'seen_train_val_split_summary.csv');
    assignCsvPath  = fullfile(manifestsRoot, 'seen_train_val_split_assignments.csv');

    fprintf('\nSplitting Seen_Pool_Raw into Seen_Train and Seen_Val\n');
    fprintf('Split seed base: %d\n\n', splitSeedBase);

    %% -----------------------------
    % Main loop
    %% -----------------------------
    for c = 1:numel(cellNames)
        cellName = cellNames{c};
        fprintf('\n====================================================\n');
        fprintf('Processing cell %d/%d: %s\n', c, numel(cellNames), cellName);
        fprintf('====================================================\n');

        rawCellRoot = fullfile(seenRawRoot, cellName);
        if ~isfolder(rawCellRoot)
            error('Raw cell folder not found: %s', rawCellRoot);
        end

        rawSessions = dir(fullfile(rawCellRoot, 'session_*'));
        if numel(rawSessions) ~= 1
            error('Expected exactly 1 raw session folder in %s, found %d.', rawCellRoot, numel(rawSessions));
        end

        rawSessionPath = fullfile(rawSessions(1).folder, rawSessions(1).name);
        rawScenarios   = fullfile(rawSessionPath, 'scenarios');
        rawAnnotations = fullfile(rawSessionPath, 'annotations');

        if ~isfolder(rawScenarios)
            error('Missing scenarios folder: %s', rawScenarios);
        end
        if ~isfolder(rawAnnotations)
            error('Missing annotations folder: %s', rawAnnotations);
        end

        matFiles = dir(fullfile(rawScenarios, 'scenario_*_data.mat'));
        if numel(matFiles) ~= expectedRawScenarioFilesPerCell
            error('Cell %s: expected %d raw scenario files, found %d.', ...
                cellName, expectedRawScenarioFilesPerCell, numel(matFiles));
        end

        % Sort files by scenario number for deterministic indexing before shuffle
        scenarioIds = zeros(numel(matFiles),1);
        for k = 1:numel(matFiles)
            scenarioIds(k) = parseScenarioId(matFiles(k).name);
        end
        [scenarioIds, order] = sort(scenarioIds);
        matFiles = matFiles(order);

        % Build train/val split with fixed per-cell seed
        thisSeed = splitSeedBase + c - 1;
        rng(thisSeed, 'twister');
        perm = randperm(numel(matFiles));

        trainIdx = perm(1:trainScenarioFilesPerCell);
        valIdx   = perm(trainScenarioFilesPerCell+1 : trainScenarioFilesPerCell+valScenarioFilesPerCell);

        trainScenarioIds = scenarioIds(trainIdx);
        valScenarioIds   = scenarioIds(valIdx);

        % Safety checks
        if numel(intersect(trainScenarioIds, valScenarioIds)) ~= 0
            error('Cell %s: overlap detected between train and val scenario IDs.', cellName);
        end

        % Destination folders
        trainCellRoot    = fullfile(seenTrainRoot, cellName);
        valCellRoot      = fullfile(seenValRoot, cellName);
        trainSessionPath = fullfile(trainCellRoot, 'session_split');
        valSessionPath   = fullfile(valCellRoot, 'session_split');

        if overwriteExisting
            if isfolder(trainCellRoot), rmdir(trainCellRoot, 's'); end
            if isfolder(valCellRoot),   rmdir(valCellRoot, 's');   end
        end

        if isfolder(trainCellRoot) || isfolder(valCellRoot)
            error(['Destination cell folder already exists for %s. ' ...
                   'Delete it first or set overwriteExisting=true.'], cellName);
        end

        ensureFolder(fullfile(trainSessionPath, 'scenarios'));
        ensureFolder(fullfile(trainSessionPath, 'annotations'));
        ensureFolder(fullfile(valSessionPath,   'scenarios'));
        ensureFolder(fullfile(valSessionPath,   'annotations'));

        % Copy selected files
        for k = 1:numel(trainIdx)
            srcMat = fullfile(matFiles(trainIdx(k)).folder, matFiles(trainIdx(k)).name);
            sid    = parseScenarioId(matFiles(trainIdx(k)).name);
            annName = sprintf('scenario_%06d_annotation.json', sid);
            srcAnn = fullfile(rawAnnotations, annName);

            if ~isfile(srcAnn)
                error('Missing annotation for train scenario %06d in cell %s.', sid, cellName);
            end

            copyfile(srcMat, fullfile(trainSessionPath, 'scenarios', matFiles(trainIdx(k)).name));
            copyfile(srcAnn, fullfile(trainSessionPath, 'annotations', annName));

            assignRows(end+1,:) = {cellName, 'train', sid, matFiles(trainIdx(k)).name, annName, thisSeed}; %#ok<AGROW>
        end

        for k = 1:numel(valIdx)
            srcMat = fullfile(matFiles(valIdx(k)).folder, matFiles(valIdx(k)).name);
            sid    = parseScenarioId(matFiles(valIdx(k)).name);
            annName = sprintf('scenario_%06d_annotation.json', sid);
            srcAnn = fullfile(rawAnnotations, annName);

            if ~isfile(srcAnn)
                error('Missing annotation for val scenario %06d in cell %s.', sid, cellName);
            end

            copyfile(srcMat, fullfile(valSessionPath, 'scenarios', matFiles(valIdx(k)).name));
            copyfile(srcAnn, fullfile(valSessionPath, 'annotations', annName));

            assignRows(end+1,:) = {cellName, 'val', sid, matFiles(valIdx(k)).name, annName, thisSeed}; %#ok<AGROW>
        end

        % Write per-cell split notes
        writeCellSplitNote(trainCellRoot, cellName, 'train', thisSeed, trainScenarioIds, rawSessionPath);
        writeCellSplitNote(valCellRoot,   cellName, 'val',   thisSeed, valScenarioIds,   rawSessionPath);

        % Validate train split
        trainValSummary = validate_phase1_dataset(trainSessionPath);
        if trainValSummary.failed_files ~= 0 || ...
           trainValSummary.bad_length ~= 0 || ...
           trainValSummary.nan_frames ~= 0 || ...
           trainValSummary.missing_annotation ~= 0 || ...
           trainValSummary.bad_sample_rate ~= 0 || ...
           trainValSummary.bad_tx_frame_len ~= 0 || ...
           trainValSummary.total_files ~= trainScenarioFilesPerCell || ...
           trainValSummary.total_frames ~= trainScenarioFilesPerCell * framesPerScenario
            error('Train split validation failed for cell %s.', cellName);
        end

        % Validate val split
        valValSummary = validate_phase1_dataset(valSessionPath);
        if valValSummary.failed_files ~= 0 || ...
           valValSummary.bad_length ~= 0 || ...
           valValSummary.nan_frames ~= 0 || ...
           valValSummary.missing_annotation ~= 0 || ...
           valValSummary.bad_sample_rate ~= 0 || ...
           valValSummary.bad_tx_frame_len ~= 0 || ...
           valValSummary.total_files ~= valScenarioFilesPerCell || ...
           valValSummary.total_frames ~= valScenarioFilesPerCell * framesPerScenario
            error('Validation split validation failed for cell %s.', cellName);
        end

        % Copy readable validation summaries to central reports folder
        trainReportSrc = fullfile(trainSessionPath, 'validation_summary.txt');
        valReportSrc   = fullfile(valSessionPath,   'validation_summary.txt');

        if isfile(trainReportSrc)
            copyfile(trainReportSrc, fullfile(reportsRoot, sprintf('validation_train_%s.txt', cellName)));
        end
        if isfile(valReportSrc)
            copyfile(valReportSrc, fullfile(reportsRoot, sprintf('validation_val_%s.txt', cellName)));
        end

        % Done flags
        makeDoneFlag(trainCellRoot);
        makeDoneFlag(valCellRoot);

        summaryRows(end+1,:) = { ...
            cellName, ...
            thisSeed, ...
            expectedRawScenarioFilesPerCell, ...
            trainScenarioFilesPerCell, ...
            valScenarioFilesPerCell, ...
            trainValSummary.total_frames, ...
            valValSummary.total_frames, ...
            'PASS'}; %#ok<AGROW>

        summaryTable = cell2table(summaryRows, ...
            'VariableNames', {'CellName','SplitSeed','RawScenarioFiles','TrainScenarioFiles', ...
                              'ValScenarioFiles','TrainFrames','ValFrames','Status'});
        writetable(summaryTable, summaryCsvPath);

        assignTable = cell2table(assignRows, ...
            'VariableNames', {'CellName','Split','ScenarioID','MatFile','AnnotationFile','SplitSeed'});
        writetable(assignTable, assignCsvPath);

        fprintf('PASS: %s -> train=%d scenarios, val=%d scenarios\n', ...
            cellName, trainScenarioFilesPerCell, valScenarioFilesPerCell);
    end

    if ~exist('summaryTable', 'var')
        summaryTable = table();
    end

    fprintf('\nAll seen-pool cells split successfully.\n');
    disp(summaryTable);
end

function ensureFolder(p)
    if ~isfolder(p)
        mkdir(p);
    end
end

function sid = parseScenarioId(fname)
    tok = regexp(fname, 'scenario_(\d+)_data\.mat', 'tokens', 'once');
    if isempty(tok)
        error('Could not parse scenario ID from file name: %s', fname);
    end
    sid = str2double(tok{1});
end

function writeCellSplitNote(cellRoot, cellName, splitName, splitSeed, scenarioIds, rawSessionPath)
    notePath = fullfile(cellRoot, 'split_manifest.txt');
    fid = fopen(notePath, 'w');

    fprintf(fid, 'CellName           : %s\n', cellName);
    fprintf(fid, 'Split              : %s\n', splitName);
    fprintf(fid, 'SplitSeed          : %d\n', splitSeed);
    fprintf(fid, 'NumScenarioFiles   : %d\n', numel(scenarioIds));
    fprintf(fid, 'RawSessionPath     : %s\n', rawSessionPath);
    fprintf(fid, '\nScenarioIDs\n');
    fprintf(fid, '-----------\n');
    for k = 1:numel(scenarioIds)
        fprintf(fid, '%06d\n', scenarioIds(k));
    end

    fclose(fid);
end

function makeDoneFlag(cellRoot)
    fid = fopen(fullfile(cellRoot, 'DONE.ok'), 'w');
    fprintf(fid, 'OK\n');
    fclose(fid);
end