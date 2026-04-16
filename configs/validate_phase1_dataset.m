function summary = validate_phase1_dataset(baseFolder)
% Validate saved CSRD Phase-1 dataset session output

if nargin < 1 || isempty(baseFolder)
    error('Provide the session folder path.');
end

scenarioFolder = fullfile(baseFolder, 'scenarios');
files = dir(fullfile(scenarioFolder, '*.mat'));

summary = struct();
summary.total_files = numel(files);
summary.loaded_files = 0;
summary.failed_files = 0;
summary.total_frames = 0;
summary.bad_length = 0;
summary.nan_frames = 0;
summary.missing_annotation = 0;
summary.bad_sample_rate = 0;
summary.bad_tx_frame_len = 0;
summary.details = {};

fprintf('Validating folder:\n%s\n\n', baseFolder);

for k = 1:numel(files)
    fpath = fullfile(files(k).folder, files(k).name);

    try
        S = load(fpath);
        summary.loaded_files = summary.loaded_files + 1;
    catch ME
        summary.failed_files = summary.failed_files + 1;
        summary.details{end+1,1} = struct( ...
            'file', files(k).name, ...
            'issue', ['LOAD_FAIL: ' ME.message]);
        continue;
    end

    vars = fieldnames(S);
    if isempty(vars)
        summary.failed_files = summary.failed_files + 1;
        summary.details{end+1,1} = struct( ...
            'file', files(k).name, ...
            'issue', 'EMPTY_MAT');
        continue;
    end

    dataVar = S.(vars{1});

    % unwrap nesting like scenarioData{1}{1}
    frames = {};
    try
        if iscell(dataVar)
            for i = 1:numel(dataVar)
                item = dataVar{i};
                if iscell(item)
                    for j = 1:numel(item)
                        frames{end+1} = item{j}; %#ok<AGROW>
                    end
                else
                    frames{end+1} = item; %#ok<AGROW>
                end
            end
        elseif isstruct(dataVar)
            for i = 1:numel(dataVar)
                frames{end+1} = dataVar(i); %#ok<AGROW>
            end
        end
    catch ME
        summary.details{end+1,1} = struct( ...
            'file', files(k).name, ...
            'issue', ['UNWRAP_FAIL: ' ME.message]);
        continue;
    end

    for i = 1:numel(frames)
        summary.total_frames = summary.total_frames + 1;
        fr = frames{i};

        if ~isstruct(fr) || ~isfield(fr, 'data')
            summary.details{end+1,1} = struct( ...
                'file', files(k).name, ...
                'frame', i, ...
                'issue', 'MISSING_DATA_FIELD');
            continue;
        end

        x = fr.data;

        if ~isequal(size(x), [1024 1])
            summary.bad_length = summary.bad_length + 1;
            summary.details{end+1,1} = struct( ...
                'file', files(k).name, ...
                'frame', i, ...
                'issue', sprintf('BAD_LENGTH_%dx%d', size(x,1), size(x,2)));
        end

        if any(isnan(x(:)))
            summary.nan_frames = summary.nan_frames + 1;
            summary.details{end+1,1} = struct( ...
                'file', files(k).name, ...
                'frame', i, ...
                'issue', 'HAS_NAN');
        end

        if ~isfield(fr, 'annotation')
            summary.missing_annotation = summary.missing_annotation + 1;
            summary.details{end+1,1} = struct( ...
                'file', files(k).name, ...
                'frame', i, ...
                'issue', 'MISSING_ANNOTATION');
            continue;
        end

        ann = fr.annotation;

        if isfield(ann, 'rx') && isstruct(ann.rx)
            if isfield(ann.rx, 'MasterClockRate')
                if ann.rx.MasterClockRate ~= 4000
                    summary.bad_sample_rate = summary.bad_sample_rate + 1;
                    summary.details{end+1,1} = struct( ...
                        'file', files(k).name, ...
                        'frame', i, ...
                        'issue', sprintf('BAD_RX_MASTERCLOCK_%g', ann.rx.MasterClockRate));
                end
            end
        end

        if isfield(ann, 'tx') && iscell(ann.tx) && ~isempty(ann.tx)
            tx1 = ann.tx{1};
            if isfield(tx1, 'SampleRate')
                if tx1.SampleRate ~= 4000
                    summary.bad_sample_rate = summary.bad_sample_rate + 1;
                    summary.details{end+1,1} = struct( ...
                        'file', files(k).name, ...
                        'frame', i, ...
                        'issue', sprintf('BAD_TX_SAMPLERATE_%g', tx1.SampleRate));
                end
            end

            if isfield(tx1, 'SamplePerFrames')
                if tx1.SamplePerFrames ~= 1024
                    summary.bad_tx_frame_len = summary.bad_tx_frame_len + 1;
                    summary.details{end+1,1} = struct( ...
                        'file', files(k).name, ...
                        'frame', i, ...
                        'issue', sprintf('BAD_TX_SAMPLEPERFRAMES_%g', tx1.SamplePerFrames));
                end
            end
        end
    end
end

fprintf('Validation summary\n');
fprintf('------------------\n');
fprintf('Total files           : %d\n', summary.total_files);
fprintf('Loaded files          : %d\n', summary.loaded_files);
fprintf('Failed files          : %d\n', summary.failed_files);
fprintf('Total frames          : %d\n', summary.total_frames);
fprintf('Bad length frames     : %d\n', summary.bad_length);
fprintf('NaN frames            : %d\n', summary.nan_frames);
fprintf('Missing annotations   : %d\n', summary.missing_annotation);
fprintf('Bad sample-rate meta  : %d\n', summary.bad_sample_rate);
fprintf('Bad tx frame-len meta : %d\n', summary.bad_tx_frame_len);

save(fullfile(baseFolder, 'validation_summary.mat'), 'summary');

% also write a readable text report
txtPath = fullfile(baseFolder, 'validation_summary.txt');
fid = fopen(txtPath, 'w');
fprintf(fid, 'Validation summary\n');
fprintf(fid, '------------------\n');
fprintf(fid, 'Total files           : %d\n', summary.total_files);
fprintf(fid, 'Loaded files          : %d\n', summary.loaded_files);
fprintf(fid, 'Failed files          : %d\n', summary.failed_files);
fprintf(fid, 'Total frames          : %d\n', summary.total_frames);
fprintf(fid, 'Bad length frames     : %d\n', summary.bad_length);
fprintf(fid, 'NaN frames            : %d\n', summary.nan_frames);
fprintf(fid, 'Missing annotations   : %d\n', summary.missing_annotation);
fprintf(fid, 'Bad sample-rate meta  : %d\n', summary.bad_sample_rate);
fprintf(fid, 'Bad tx frame-len meta : %d\n', summary.bad_tx_frame_len);

fprintf(fid, '\nDetailed issues\n');
fprintf(fid, '---------------\n');
for k = 1:numel(summary.details)
    fprintf(fid, '%s\n', evalc('disp(summary.details{k})'));
end
fclose(fid);
end