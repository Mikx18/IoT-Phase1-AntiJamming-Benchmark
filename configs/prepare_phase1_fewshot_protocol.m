function protocol = prepare_phase1_fewshot_protocol()
% prepare_phase1_fewshot_protocol
% Freeze the 5-run Phase-1 few-shot evaluation protocol by reading the
% seed manifest and materializing support/test manifests.
%
% What this does:
%   1) Reads the seed manifest CSV.
%   2) Locates the archived SWI reservoir and SWI fixed test bank.
%   3) Expands each scenario file into frame-level entries assuming the
%      frozen dataset design of 4 frames per scenario.
%   4) Creates 5 runs using the frozen support-sampling seeds.
%   5) Enforces nested supports within each run: 1-shot ⊂ 5-shot ⊂ 10-shot.
%   6) Writes CSV manifests plus a MAT bundle under:
%         Phase1_FinalDataset\manifests\fewshot_protocol
%
% What this does NOT do:
%   - It does not retrain the model.
%   - It does not modify the dataset.
%   - It does not sample from the SWI fixed test bank.
%
% Expected frozen dataset counts:
%   SWI reservoir : 225 scenarios x 4 frames = 900 frames
%   SWI test bank :  25 scenarios x 4 frames = 100 frames

    %% -----------------------------
    % User settings
    %% -----------------------------
    datasetRoot = 'C:\Users\user\OneDrive\Yeungnam University\Papers-Yeungnam\3. Information Fusion (FOCUS)\Dataset';
    finalRoot   = fullfile(datasetRoot, 'Phase1_FinalDataset');

    % Preferred location after you copy the CSV into your dataset folder.
    preferredSeedManifest = fullfile(finalRoot, 'manifests', 'Phase1_Seed_Manifest.csv');

    % Fallback: if you saved the CSV with lowercase or slightly different name.
    fallbackSeedManifest1 = fullfile(finalRoot, 'manifests', 'phase1_seed_manifest.csv');
    fallbackSeedManifest2 = fullfile(finalRoot, 'manifests', 'Seed_Manifest.csv');

    framesPerScenario = 4;
    numRuns           = 5;
    shotList          = [1 5 10];
    overwriteOutputs  = true;

    %% -----------------------------
    % Paths
    %% -----------------------------
    manifestsRoot = fullfile(finalRoot, 'manifests');
    outputRoot    = fullfile(manifestsRoot, 'fewshot_protocol');

    reservoirRoot = fullfile(finalRoot, 'SWI_Reservoir_Raw', 'SWI_Reservoir');
    testBankRoot  = fullfile(finalRoot, 'SWI_TestBank_Raw',  'SWI_TestBank');

    ensureFolder(manifestsRoot);
    ensureFolder(outputRoot);

    if overwriteOutputs && isfolder(outputRoot)
        % Keep the folder but clear prior protocol files.
        deleteIfExists(fullfile(outputRoot, '*.csv'));
        deleteIfExists(fullfile(outputRoot, '*.mat'));
        deleteIfExists(fullfile(outputRoot, '*.txt'));
    end

    %% -----------------------------
    % Resolve seed manifest
    %% -----------------------------
    seedManifestPath = '';
    candidates = {preferredSeedManifest, fallbackSeedManifest1, fallbackSeedManifest2};
    for i = 1:numel(candidates)
        if isfile(candidates{i})
            seedManifestPath = candidates{i};
            break;
        end
    end

    if isempty(seedManifestPath)
        error(['Could not find Phase1_Seed_Manifest.csv under %s. ' ...
               'Copy the CSV into Phase1_FinalDataset\\manifests first.'], manifestsRoot);
    end

    seedTable = readtable(seedManifestPath, 'TextType', 'string');

    %% -----------------------------
    % Resolve archived SWI sessions
    %% -----------------------------
    reservoirSessionPath = findSingleSessionFolder(reservoirRoot, 'SWI reservoir');
    testBankSessionPath  = findSingleSessionFolder(testBankRoot,  'SWI test bank');

    reservoirScenarioDir = fullfile(reservoirSessionPath, 'scenarios');
    testBankScenarioDir  = fullfile(testBankSessionPath,  'scenarios');

    if ~isfolder(reservoirScenarioDir)
        error('Missing reservoir scenarios folder: %s', reservoirScenarioDir);
    end
    if ~isfolder(testBankScenarioDir)
        error('Missing test-bank scenarios folder: %s', testBankScenarioDir);
    end

    %% -----------------------------
    % Build frame catalogs
    %% -----------------------------
    reservoirCatalog = buildFrameCatalog(reservoirScenarioDir, 'SWI_Reservoir', framesPerScenario);
    testBankCatalog  = buildFrameCatalog(testBankScenarioDir,  'SWI_TestBank',  framesPerScenario);

    if height(reservoirCatalog) ~= 900
        error('Expected 900 SWI reservoir frames, found %d.', height(reservoirCatalog));
    end
    if height(testBankCatalog) ~= 100
        error('Expected 100 SWI test-bank frames, found %d.', height(testBankCatalog));
    end

    %% -----------------------------
    % Pull frozen dataset-generation seeds
    %% -----------------------------
    seenCellBaseSeed = getDatasetSeed(seedTable, "SEEN_CELL_BASE");
    seenSplitBaseSeed = getDatasetSeed(seedTable, "SEEN_SPLIT_BASE");
    swiReservoirSeed = getDatasetSeed(seedTable, "SWI_RESERVOIR");
    swiTestBankSeed = getDatasetSeed(seedTable, "SWI_TESTBANK");

    %% -----------------------------
    % Write static catalogs
    %% -----------------------------
    writetable(reservoirCatalog, fullfile(outputRoot, 'swi_reservoir_frame_catalog.csv'));
    writetable(testBankCatalog,  fullfile(outputRoot, 'swi_testbank_frame_catalog.csv'));

    fixedTestBank = testBankCatalog;
    fixedTestBank.Run = repmat("ALL", height(fixedTestBank), 1);
    fixedTestBank.Usage = repmat("TEST", height(fixedTestBank), 1);
    fixedTestBank.TestBankSeed = repmat(swiTestBankSeed, height(fixedTestBank), 1);
    fixedTestBank.SupportSamplingSeed = nan(height(fixedTestBank), 1);
    fixedTestBank.ModelInitializationSeed = nan(height(fixedTestBank), 1);
    writetable(fixedTestBank, fullfile(outputRoot, 'phase1_fixed_testbank_manifest.csv'));

    %% -----------------------------
    % Create per-run nested support manifests
    %% -----------------------------
    summaryRows = cell(numRuns, 10);
    runBundles = cell(numRuns, 1);

    for runIdx = 1:numRuns
        runName = sprintf('Run_%d', runIdx);
        supportSeed = getAdaptationSeed(seedTable, "SUPPORT_SAMPLING", runName);
        modelSeed   = getAdaptationSeed(seedTable, "MODEL_INITIALIZATION", runName);

        rng(double(supportSeed), 'twister');
        perm = randperm(height(reservoirCatalog));
        support10 = reservoirCatalog(perm(1:10), :);
        support10.SupportRank = (1:10)';

        runTables = cell(numel(shotList), 1);
        for s = 1:numel(shotList)
            shot = shotList(s);
            T = support10(1:shot, :);
            T.Run = repmat(string(runName), height(T), 1);
            T.Usage = repmat("SUPPORT", height(T), 1);
            T.ShotCount = repmat(shot, height(T), 1);
            T.SupportSamplingSeed = repmat(supportSeed, height(T), 1);
            T.ModelInitializationSeed = repmat(modelSeed, height(T), 1);
            runTables{s} = movevars(T, {'Run','Usage','ShotCount','SupportSamplingSeed','ModelInitializationSeed'}, 'Before', 1);
        end

        runSupportTable = vertcat(runTables{:});
        writetable(runSupportTable, fullfile(outputRoot, sprintf('phase1_%s_support_nested.csv', lower(runName))));

        runInfo = table( ...
            string(runName), supportSeed, modelSeed, ...
            1, 5, 10, ...
            string(support10.FrameID(1)), ...
            string(support10.FrameID(5)), ...
            string(support10.FrameID(10)), ...
            'VariableNames', {'Run','SupportSamplingSeed','ModelInitializationSeed', ...
                              'MinShot','MidShot','MaxShot', ...
                              'Shot1LastFrameID','Shot5LastFrameID','Shot10LastFrameID'});
        writetable(runInfo, fullfile(outputRoot, sprintf('phase1_%s_run_info.csv', lower(runName))));

        summaryRows(runIdx, :) = { ...
            runName, supportSeed, modelSeed, ...
            height(runSupportTable(runSupportTable.ShotCount==1,:)), ...
            height(runSupportTable(runSupportTable.ShotCount==5,:)), ...
            height(runSupportTable(runSupportTable.ShotCount==10,:)), ...
            string(support10.FrameID(1)), ...
            string(support10.FrameID(5)), ...
            string(support10.FrameID(10)), ...
            "PASS"};

        runBundles{runIdx} = struct( ...
            'run_name', runName, ...
            'support_sampling_seed', supportSeed, ...
            'model_initialization_seed', modelSeed, ...
            'support10', support10, ...
            'support_table', runSupportTable, ...
            'test_bank', fixedTestBank);
    end

    summaryTable = cell2table(summaryRows, ...
        'VariableNames', {'Run','SupportSamplingSeed','ModelInitializationSeed', ...
                          'Shot1Count','Shot5Count','Shot10Count', ...
                          'Shot1LastFrameID','Shot5LastFrameID','Shot10LastFrameID','Status'});
    writetable(summaryTable, fullfile(outputRoot, 'phase1_fewshot_protocol_summary.csv'));

    %% -----------------------------
    % Human-readable note
    %% -----------------------------
    notePath = fullfile(outputRoot, 'phase1_fewshot_protocol_notes.txt');
    fid = fopen(notePath, 'w');
    fprintf(fid, 'Phase-1 few-shot protocol freeze\n');
    fprintf(fid, '================================\n\n');
    fprintf(fid, 'Seed manifest used : %s\n', seedManifestPath);
    fprintf(fid, 'Reservoir session  : %s\n', reservoirSessionPath);
    fprintf(fid, 'Test-bank session  : %s\n\n', testBankSessionPath);
    fprintf(fid, 'Frozen dataset-generation seeds\n');
    fprintf(fid, '-------------------------------\n');
    fprintf(fid, 'Seen cell base seed : %d\n', seenCellBaseSeed);
    fprintf(fid, 'Seen split base seed: %d\n', seenSplitBaseSeed);
    fprintf(fid, 'SWI reservoir seed  : %d\n', swiReservoirSeed);
    fprintf(fid, 'SWI test-bank seed  : %d\n\n', swiTestBankSeed);
    fprintf(fid, 'Frozen counts\n');
    fprintf(fid, '-------------\n');
    fprintf(fid, 'SWI reservoir frames: %d\n', height(reservoirCatalog));
    fprintf(fid, 'SWI test-bank frames: %d\n\n', height(testBankCatalog));
    fprintf(fid, 'Rules\n');
    fprintf(fid, '-----\n');
    fprintf(fid, '1) Support samples are drawn ONLY from the SWI reservoir.\n');
    fprintf(fid, '2) The SWI fixed test bank is used as-is for every run.\n');
    fprintf(fid, '3) Within each run, support sets are nested: 1-shot subset of 5-shot subset of 10-shot.\n');
    fprintf(fid, '4) Support sampling seeds and model-init seeds are distinct across runs.\n');
    fprintf(fid, '5) This helper creates manifests only; it does not modify archived dataset files.\n');
    fclose(fid);

    %% -----------------------------
    % MAT bundle
    %% -----------------------------
    protocol = struct();
    protocol.seed_manifest_path = seedManifestPath;
    protocol.reservoir_session_path = reservoirSessionPath;
    protocol.testbank_session_path = testBankSessionPath;
    protocol.frames_per_scenario = framesPerScenario;
    protocol.shot_list = shotList;
    protocol.dataset_generation_seeds = struct( ...
        'seen_cell_base_seed', seenCellBaseSeed, ...
        'seen_split_base_seed', seenSplitBaseSeed, ...
        'swi_reservoir_seed', swiReservoirSeed, ...
        'swi_testbank_seed', swiTestBankSeed);
    protocol.reservoir_catalog = reservoirCatalog;
    protocol.testbank_catalog = testBankCatalog;
    protocol.fixed_testbank = fixedTestBank;
    protocol.run_summary = summaryTable;
    protocol.runs = runBundles;

    save(fullfile(outputRoot, 'phase1_fewshot_protocol.mat'), 'protocol');

    fprintf('\nPhase-1 few-shot protocol freeze complete.\n');
    fprintf('Output folder: %s\n', outputRoot);
    disp(summaryTable);
end

function ensureFolder(p)
    if ~isfolder(p)
        mkdir(p);
    end
end

function deleteIfExists(pattern)
    files = dir(pattern);
    for i = 1:numel(files)
        fp = fullfile(files(i).folder, files(i).name);
        if isfile(fp)
            delete(fp);
        end
    end
end

function sessionPath = findSingleSessionFolder(rootFolder, label)
    if ~isfolder(rootFolder)
        error('%s root folder not found: %s', label, rootFolder);
    end

    d = dir(fullfile(rootFolder, 'session_*'));
    d = d([d.isdir]);
    d = d(~ismember({d.name}, {'.','..'}));

    if numel(d) ~= 1
        error('Expected exactly 1 archived session under %s, found %d.', rootFolder, numel(d));
    end

    sessionPath = fullfile(d(1).folder, d(1).name);
end

function catalog = buildFrameCatalog(scenarioDir, poolName, framesPerScenario)
    files = dir(fullfile(scenarioDir, 'scenario_*_data.mat'));
    if isempty(files)
        error('No scenario MAT files found in %s', scenarioDir);
    end

    scenarioIds = zeros(numel(files),1);
    for i = 1:numel(files)
        scenarioIds(i) = parseScenarioId(files(i).name);
    end
    [scenarioIds, order] = sort(scenarioIds);
    files = files(order);

    nFrames = numel(files) * framesPerScenario;
    Pool = strings(nFrames,1);
    ScenarioID = zeros(nFrames,1);
    FrameIndex = zeros(nFrames,1);
    FrameID = strings(nFrames,1);
    MatFile = strings(nFrames,1);
    MatFilePath = strings(nFrames,1);

    row = 0;
    for i = 1:numel(files)
        sid = scenarioIds(i);
        fpath = fullfile(files(i).folder, files(i).name);
        for k = 1:framesPerScenario
            row = row + 1;
            Pool(row) = string(poolName);
            ScenarioID(row) = sid;
            FrameIndex(row) = k;
            FrameID(row) = sprintf('scenario_%06d_frame_%02d', sid, k);
            MatFile(row) = string(files(i).name);
            MatFilePath(row) = string(fpath);
        end
    end

    catalog = table(Pool, ScenarioID, FrameIndex, FrameID, MatFile, MatFilePath);
end

function sid = parseScenarioId(fname)
    tok = regexp(fname, 'scenario_(\d+)_data\.mat', 'tokens', 'once');
    if isempty(tok)
        error('Could not parse scenario ID from file name: %s', fname);
    end
    sid = str2double(tok{1});
end

function seed = getDatasetSeed(seedTable, nameValue)
    mask = seedTable.Category == "DATASET_GENERATION" & seedTable.Name == nameValue;
    if nnz(mask) ~= 1
        error('Could not resolve dataset-generation seed for %s.', nameValue);
    end
    seed = double(seedTable.Seed(find(mask, 1, 'first')));
end

function seed = getAdaptationSeed(seedTable, nameValue, runName)
    mask = seedTable.Category == "ADAPTATION" & seedTable.Name == nameValue & seedTable.Run == runName;
    if nnz(mask) ~= 1
        error('Could not resolve adaptation seed for %s / %s.', nameValue, runName);
    end
    seed = double(seedTable.Seed(find(mask, 1, 'first')));
end
