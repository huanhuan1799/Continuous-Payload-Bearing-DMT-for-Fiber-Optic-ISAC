%% CP-DMT distributed acoustic sensing 
% Reference implementation for noncommercial use only. See LICENSE.
% Keep the supplied DAS reference MAT in DMT_ISAC_CP_TX_R1_output/.
% Place the two original CSV files beside this script. Run the script for
% recording 1. To process recording 2, change the input filename below
% from ..._1.csv to ..._2.csv and run the script again.
% Oscilloscope CSV channels in acquisition order
%   Column 1 records the reference beat from a balanced photodetector (BPD).
%   It is skipped because the original TX waveform in the MAT file supplies the reference.
%   Column 2 records the Rayleigh backscatter beat from the sensing BPD for DAS.
%   Column 3 records the forward communication signal from a direct-detection
%   photodetector (PD). It is skipped because payload recovery is separate from DAS.
%   Column 4 records the arbitrary waveform generator (AWG) tap for timing only.
% Section III-A describes blockwise CP removal and frequency-domain
% channel reconstruction. Fig. 4(a) illustrates the CP-DMT waveform structure.
%% Reference implementation
% This reference implementation follows the same principles as those
% presented in the paper "A Continuous Payload-Bearing Discrete Multitone
% Modulation Framework for Fiber-Optic Integrated Sensing and Communication".
% The experimental parameters differ from those reported in the paper.
% The accompanying measurements are provided to demonstrate the method.
clc; clear;
if ~strcmp(getenv('DMT_ISAC_CP_DAS_HEADLESS'),'1'), close all; end

%% Input files and optional path overrides
scriptDir=fileparts(mfilename('fullpath'));if isempty(scriptDir),scriptDir=pwd;end
inputCsvFile=fullfile(scriptDir, ...
    'DMT_CP_1G_600Hz_3V_5_2km_end_DAS_130mv_quad_+5db_-15db_112mA_1.csv');
txReferenceFile=fullfile(scriptDir,'DMT_ISAC_CP_TX_R1_output', ...
    'DMT_ISAC_CP_TX_R1_5200m_213blk_256MHzBW_0MHzIF_1600MSa_receiver_reference.mat');
if ~isempty(getenv('DMT_ISAC_CP_AWGBPD_INPUT_CSV')),inputCsvFile=getenv('DMT_ISAC_CP_AWGBPD_INPUT_CSV');end
if ~isempty(getenv('DMT_ISAC_CP_TX_REFERENCE')),txReferenceFile=getenv('DMT_ISAC_CP_TX_REFERENCE');end
phaseLowerCutoff_Hz = 30;

%% Acquisition and reconstruction settings
validateattributes(phaseLowerCutoff_Hz,{'numeric'}, ...
    {'real','finite','scalar','>',0,'<',1200},mfilename,'phaseLowerCutoff_Hz');

cfg.phaseLowerCutoff_Hz = double(phaseLowerCutoff_Hz);
cfg.scriptDir = scriptDir;

cfg.inputCsv = inputCsvFile;
cfg.txReferenceFile = txReferenceFile;
cfg.fiberLength_m = 5200;
cfg.ddcSourceColumn = 2;
cfg.timingSourceColumn = 4; % Sole clock and electrical range reference.

% Scale the regularizer and retained-bin threshold by the median active power.
cfg.fdeRegularizationRelative = 1e-3;
cfg.fdeActivePowerFloorRelative = 1e-4;

% Recover the complex optical-field perturbation in Eqs. (3)-(6) by
% filtering and downconverting the beat with the shifted local oscillator.
cfg.FsAdc_Hz = 1e9;
cfg.aomShift_Hz = 200e6;
cfg.digitalIf_Hz = cfg.aomShift_Hz; % Optical carrier beat.
cfg.conjugateSelectedUpperBeat = true;
cfg.ddcDecimation = 2;
cfg.FsCache_Hz = cfg.FsAdc_Hz/cfg.ddcDecimation;
cfg.FsProcess_Hz = 400e6;

% Raw-RF bandpass, guarded low-pass, 2:1 cache decimation and 4/5 resample.
cfg.enableRxRfBandpass = true;
cfg.rfPassband_Hz = [72e6 328e6];
cfg.rfStopband_Hz = [60e6 340e6];
cfg.rfPassbandRipple_dB = 0.10;
cfg.rfStopbandAttenuation_dB = 80;
cfg.ddcPassbandGuard_Hz = 3.125e6;
cfg.ddcStopbandEdge_Hz = 170e6;
cfg.ddcFirOrder = 1000;
cfg.ddcKaiserBeta = 10.5;
cfg.enableDcoCarrierRejection = true;
cfg.dcoCarrierStopbandEdge_Hz = 1.0e6;
cfg.dcoCarrierPassbandEdge_Hz = 2.5e6;
cfg.dcoCarrierStopbandAttenuation_dB = 80;
cfg.dcoCarrierPassbandRipple_dB = 0.10;
cfg.csvBlockRows = 1e6;
cfg.expectedRawSamplesPerRecord = 50e6;
% Check the acquisition and filter settings before reusing cached samples.
cfg.ddcCacheLayoutVersion = 9;
cfg.reuseDdcCache = true;

cfg.awgTimingCacheVersion = 9;
cfg.awgTimingLowpassOrder = 1000;
cfg.awgTimingLowpassCutoff_Hz = 140e6;
cfg.awgTimingLowpassKaiserBeta = 10.5;
cfg.awgTimingDcBlockPole = 0.9999;
% Processing-grid offset from filtered AWG timing to zero-range return timing.
% Positive means a zero-range return arrives later than the AWG tap.
% NaN uses zero and explicitly marks absolute fiber zero as uncalibrated.
cfg.awgToSensingDelaySamples=cp_optional_delay_env_local('DMT_ISAC_CP_AWG_TO_SENSING_DELAY_SAMPLES',NaN);
cfg.awgToSensingDelayCalibrated=isfinite(cfg.awgToSensingDelaySamples);
if ~cfg.awgToSensingDelayCalibrated,cfg.awgToSensingDelaySamples=0;end
cfg.frameGuardSec=56e-6; % Fixed margin for complete observation windows.

cfg.syncFoldMaximumPeriods = 32;
cfg.syncKnownDmtSamples = 16384;
cfg.syncRefineSpanSec = 2.0e-6;
cfg.syncMinimumCpMetric = 0.10;

% Clock-calibration acceptance only; these do not gate DAS frames.
cfg.syncMinimumBlockIdScore = 0.12;
cfg.syncMinimumSequenceAnchorMargin_dB = 3;
cfg.minimumFrames = 8;
cfg.maximumFramesToProcess = Inf;
cfg.enableCommonCfoCorrection = true;

% DAS phase and frequency-diversity settings.
cfg.gaugeLength_m = 8;
cfg.distanceOffset_m = 0; % Optional launch and cable delay correction.
cfg.phaseRange_m = [30 5000]; % Range of gauge centers for phase recovery.
% Use the full band and overlapping subbands to form replicas for Eq. (23).
cfg.rvsNumSubbands = 16; % Overlapping subbands; the full-band view is additional.
cfg.rvsSubbandFraction = 0.50; % Subband width as a fraction of the active bins.
cfg.rvsIncludeFullBand = true;
cfg.frequencyNoiseRidgeRelative = 0.02;
cfg.frequencyFusionBatchRows = 128;
% Score each gauge using the weaker of its two endpoint amplitudes.
% Score=min(median(abs(C_left)),median(abs(C_right))) over valid frames.
cfg.phaseWeakBinRejectFraction = 0.00;
cfg.phaseMaximumWrappedIncrement_rad = 0.95*pi; % Reject both endpoints before unwrapping.
% Leave a margin below pi. This rejects unreliable connections, but cannot
% prove the true unwrapped increment was below pi or repair temporal aliasing.
% Original numerical minimum for segment-wise phase filtering; not a gate.
cfg.phaseFilterMinimumContinuousFrames = 8;
cfg.phaseBand_Hz = [cfg.phaseLowerCutoff_Hz 1200];
cfg.vibrationRegionWidth_m = 8; % Width of the region used for vibration statistics.
cfg.vibrationRegionSearchRange_m = [4900 5000]; % Search only after common range alignment.
% Select independently within the user-specified search interval.
% This analysis-only interval never changes the channel or phase reconstruction.
cfg.phaseMapColorLimits_rad = [-3 3];
cfg.phaseZoomRange_m = cfg.vibrationRegionSearchRange_m; % Display the entire ROI search interval.
cfg.tracePsdNfft = 4096;
% Select a measured gauge trace by spatial agreement within the vibration region.
cfg.traceSelectionMode = 'SPATIAL_CONSENSUS_THEN_STRONGEST';
% Set 'STRONGEST_COMPLETE' to reproduce the previous maximum-activity rule.
cfg.traceMinimumSpatialCorrelation = 0.90; % Absolute, zero-lag Pearson correlation.
cfg.traceMinimumConsistentBins = 3; % Support count, not independent statistical samples.

cfg.frameMinimumActiveFraction = 0.95;
cfg.frameMaximumClosureNmse_dB = -10;
cfg.frameMinimumMainToTail_dB = 3;
cfg.minimumValidAdjacentPairFraction = 0.60;
cfg.frequencyTrainingFraction = 0.50;

cfg.saveChannelMatrix = true;
cfg.saveFrequencyResponseMatrix = false;
cfg.saveResultMat = false; % Set true to retain full result; summaries/phase CSV always written.
cfg.outputCsvFilename = ''; % Default summary beside the acquisition.
% Keep the phase maps and trace diagnostics interactive by default.
cfg.makeFigures = true;
cfg.showFigures = true;
cfg.headlessRun=strcmp(getenv('DMT_ISAC_CP_DAS_HEADLESS'),'1');
if cfg.headlessRun,cfg.makeFigures=false;cfg.showFigures=false;end
if strcmp(getenv('DMT_ISAC_CP_DAS_FIGURES'),'hidden')
    cfg.makeFigures=true;cfg.showFigures=false;
end
validateattributes(cfg.phaseWeakBinRejectFraction,{'numeric'}, ...
    {'real','finite','scalar','>=',0,'<',1});
validateattributes(cfg.phaseMaximumWrappedIncrement_rad,{'numeric'}, ...
    {'real','finite','scalar','>',0,'<=',pi});
validateattributes(cfg.phaseFilterMinimumContinuousFrames,{'numeric'}, ...
    {'real','finite','scalar','integer','>=',3});

%% Load the transmitted spectra and verify the CP geometry

if exist(cfg.txReferenceFile,'file') ~= 2
    error('Cannot find the supplied DAS reference MAT at %s.',cfg.txReferenceFile);
end
loadedTx = load(cfg.txReferenceFile,'tx');
if ~isfield(loadedTx,'tx')
    error('TX reference MAT does not contain struct tx.');
end
tx = loadedTx.tx;
assert(isfield(tx,'fiberLength_m') && abs(tx.fiberLength_m-cfg.fiberLength_m)<1e-6, ...
    'Use the new 5200-m DMT_ISAC_CP_TX_R1 reference; the 10-km MAT is incompatible.');
clear loadedTx;

requiredTxFields = {'referenceVersion','version','FsBB_Hz','FsAWG_Hz','fIF_Hz', ...
    'aomShift_Hz','fiberLength_m','vg_mps','NfftBB','LcpBB', ...
    'NblockBB','NsuffixBB','NperiodBB','periodSec','activeMaskBB', ...
    'selectedAomBeatBand_Hz','actualActiveBasebandEdge_Hz', ...
    'superframeBlocks','tagPairBinsMatlab', ...
    'tagCodebook', ...
    'tagReferenceSymbols', ...
    'XopticalFieldBlocksBB', ...
    'dcoCentreGuard_Hz', ...
    'toneReservationBinsMatlab','nominalDsoRecordSec', ...
    'nominalCompleteSuperframes','nominalDsoRemainderSec', ...
    'dcoBiasSigma','dcoClippingFraction','dcoBiasImplementation', ...
    'B_DCO_electricalSigma','digitalOneSidedClippingEnabled', ...
    'opticalDcBiasSource','awgWaveformDcMeanNormalized'};
for fieldIndex = 1:numel(requiredTxFields)
    if ~isfield(tx,requiredTxFields{fieldIndex})
        error('TX reference is missing field tx.%s.', ...
            requiredTxFields{fieldIndex});
    end
end

if tx.referenceVersion ~= 10 || tx.version ~= 10 || ...
        tx.superframeBlocks ~= 213 || ...
        ~isfield(tx,'dmtHermitianSymmetry') || ~tx.dmtHermitianSymmetry || ...
        ~isfield(tx,'mzmBiasMode') || ~strcmp(tx.mzmBiasMode,'QUADRATURE') || ...
        tx.dcoBiasSigma ~= 0 || tx.dcoClippingFraction ~= 0 || ...
        tx.B_DCO_electricalSigma ~= 0 || ...
        logical(tx.digitalOneSidedClippingEnabled) || ...
        ~strcmpi(tx.dcoBiasImplementation, ...
        'MZM_QUADRATURE_OPTICAL_CARRIER_AWG_AC_COUPLED') || ...
        ~strcmpi(tx.opticalDcBiasSource,'MZM_QUADRATURE_BIAS') || ...
        abs(tx.awgWaveformDcMeanNormalized) > 1e-12
    error(['This receiver requires the V42B referenceVersion=10, ', ...
        '213-block quadrature-MZM TX MAT: zero-mean AWG drive, no ', ...
        'digital DC bias or one-sided clipping.']);
end
if abs(tx.FsBB_Hz-320e6) > 1 || ...
        abs(tx.FsAWG_Hz-1.6e9) > 1 || abs(tx.fIF_Hz) > 1 || ...
        abs(tx.aomShift_Hz-200e6) > 1 || ...
        abs(tx.actualActiveBasebandEdge_Hz-121.75e6) > 1 || ...
        max(abs(tx.selectedAomBeatBand_Hz-[78.25e6 321.75e6])) > 1
    error('The selected MAT is not the expected 320/1600-MSa/s V42B reference.');
end
referencePeak = max(abs(double(tx.XopticalFieldBlocksBB(:))));
referenceDcPeak = max(abs(double(tx.XopticalFieldBlocksBB(1,:))));
if ~isfinite(referencePeak) || referencePeak <= 0 || ...
        referenceDcPeak > 1e-6*referencePeak
    error(['XopticalFieldBlocksBB must contain the final zero-mean AWG ', ...
        'linear-field reference; its DC bin is not zero.']);
end
if exist('resample','file') ~= 2 || exist('ellip','file') ~= 2
    error('Signal Processing Toolbox functions resample() and ellip() are required.');
end

[processP,processQ] = rat(cfg.FsProcess_Hz/tx.FsBB_Hz,1e-12);
if processP ~= 5 || processQ ~= 4
    error('The adopted 400/320-MSa/s reconstruction ratio must be 5/4.');
end
scaleLength = @(n) n*processP/processQ;
lengthsBB = [tx.NfftBB tx.LcpBB tx.NblockBB tx.NsuffixBB tx.NperiodBB];
if any(abs(scaleLength(lengthsBB)-round(scaleLength(lengthsBB))) > 1e-12)
    error('TX block lengths do not map to integer 400-MSa/s lengths.');
end
Nfft = round(scaleLength(tx.NfftBB));
Lcp = round(scaleLength(tx.LcpBB));
Nblock = round(scaleLength(tx.NblockBB));
Nsuffix = round(scaleLength(tx.NsuffixBB));
Nperiod = round(scaleLength(tx.NperiodBB));
NenergyResponse = round(scaleLength(tx.energyReferenceLengthBB));
NfullResponse = round(scaleLength(tx.sensingResponseLengthBB));
cpSyncLength = round(scaleLength(tx.cpSyncLenBB));
% The round-trip delay determines the number of channel taps in Eq. (13).
% Eq. (33) requires the CP to cover the preceding Mcell - 1 samples.
Mcell = round((2*tx.fiberLength_m/tx.vg_mps)*cfg.FsProcess_Hz)+1;
dz = tx.vg_mps/(2*cfg.FsProcess_Hz);
if Lcp < Mcell-1 || Nfft < Mcell || Nblock ~= Lcp+Nfft
    error('The 400-MSa/s CP/FDE lengths do not cover the sensing memory.');
end
if tx.syncVersion ~= 4 || cpSyncLength < 16 || Nsuffix ~= 0 || ...
        Nperiod ~= Nblock || NenergyResponse ~= Nperiod || ...
        NfullResponse ~= Nperiod
    error('The selected TX reference has inconsistent geometry.');
end

% Map the exact occupied frequency interval to the 400-MSa/s FFT grid.
fGrid_Hz = (0:Nfft-1).'*cfg.FsProcess_Hz/Nfft;
fGrid_Hz(fGrid_Hz >= cfg.FsProcess_Hz/2) = ...
    fGrid_Hz(fGrid_Hz >= cfg.FsProcess_Hz/2)-cfg.FsProcess_Hz;
activeEdge_Hz = tx.actualActiveBasebandEdge_Hz;
if abs(tx.dcoCentreGuard_Hz-3.125e6) > 1
    error(['CP TX centre guard is %.6f MHz; the fair CP/NOCP receiver ', ...
        'plan requires 3.125 MHz.'],tx.dcoCentreGuard_Hz/1e6);
end
activeMask = abs(fGrid_Hz) >= tx.dcoCentreGuard_Hz & ...
    abs(fGrid_Hz) <= activeEdge_Hz;
if nnz(activeMask) < 0.5*Nfft
    error('Unexpected active aperture on the 400-MSa/s FDE grid.');
end

cfg.ddcPassbandEdge_Hz = activeEdge_Hz+cfg.ddcPassbandGuard_Hz;
cfg.ddcFirCutoff_Hz = ...
    (cfg.ddcPassbandEdge_Hz+cfg.ddcStopbandEdge_Hz)/2;

%% Output files and acquisition caches

    [dataDir,inputStem,inputExtension] = fileparts(cfg.inputCsv);
    if ~strcmpi(inputExtension,'.csv') || isempty(inputStem)
        error('cfg.inputCsv must name a four-column CSV file.');
    end
    if exist(cfg.inputCsv,'file') ~= 2
        error('Cannot find experimental DSO CSV: %s',cfg.inputCsv);
    end

% Never repeat an arbitrarily long oscilloscope filename in nested cache and
% result paths.  The full original stem remains in all metadata/tables; only
% filesystem artifact names use this deterministic short key.
pathStem=make_path_safe_stem_local(inputStem,36);
cacheRoot=fullfile(dataDir,'DMT_DAS_CP_RX_LOAOM_AWGBPDR1_cache');
summaryRoot=fullfile(dataDir,'DMT_DAS_CP_RX_LOAOM_AWGBPDR1_results');
v=strtrim(getenv('DMT_ISAC_CP_AWGBPD_OUTPUT_ROOT'));
if ~isempty(v),cacheRoot=fullfile(v,'cache');summaryRoot=fullfile(v,'results');end
cfg.cacheDir=fullfile(cacheRoot,pathStem);cfg.outputDir=fullfile(summaryRoot,pathStem);
if ~exist(cfg.cacheDir,'dir'),mkdir(cfg.cacheDir);end
if ~exist(cfg.outputDir,'dir'),mkdir(cfg.outputDir);end
if isempty(cfg.outputCsvFilename)
    cfg.outputCsv=fullfile(summaryRoot,[pathStem '_summary.csv']);
elseif isempty(fileparts(cfg.outputCsvFilename))
    cfg.outputCsv=fullfile(summaryRoot,cfg.outputCsvFilename);
else
    cfg.outputCsv=cfg.outputCsvFilename;
end
if ~exist(fileparts(cfg.outputCsv),'dir'),mkdir(fileparts(cfg.outputCsv));end
cacheFile=fullfile(cfg.cacheDir,'return500M.bin');cacheMetaFile=fullfile(cfg.cacheDir,'return500M.mat');
awgTimingCacheFile=fullfile(cfg.cacheDir,'awg500M.bin');awgTimingMetaFile=fullfile(cfg.cacheDir,'awg500M.mat');

assert(cfg.timingSourceColumn==4 && cfg.ddcSourceColumn==2,'DAS requires AWG column 4 and echo column 2.');

%% Recover the backscattered field and the AWG timing signal

    [ddcMeta,cacheFile] = build_ddc_cache_local( ...
        cfg.inputCsv,cacheFile,cacheMetaFile,cfg,tx);
    supportedRawRows = cfg.expectedRawSamplesPerRecord*[1 2];
    if ~any(ddcMeta.rawRows == supportedRawRows)
        warning(['The DSO record contains %d raw rows; the declared ', ...
            'experiment lengths are %d (50 ms) or %d (100 ms). ', ...
            'Processing will continue, but superframe coverage and ', ...
            'slow-time duration must be checked.'], ...
            ddcMeta.rawRows,supportedRawRows(1),supportedRawRows(2));
    end
    ddcMeta.FsCache_Hz = cfg.FsCache_Hz;
    ddcMeta.FsProcess_Hz = cfg.FsProcess_Hz;
    ddcMeta.finalRateConversion = ...
        '500MSa/s_TO_400MSa/s_RESAMPLE_4_OVER_5';
    [timingSignal,timingMeta] = ...
        read_or_build_awg_timing_cache_local(cfg.inputCsv, ...
        awgTimingCacheFile,awgTimingMetaFile,cfg);
% Section IV uses CP correlation, pilot-pair identification and a known
% symbol match to fit the sampling clock. Only the timing tap is needed here.
clock=cp_clock_markers_local(timingSignal,Nperiod,Nblock,Nsuffix,Nfft, ...
    Lcp,cpSyncLength,tx,processP,processQ,cfg);
timingLength=numel(timingSignal);
clear timingSignal;
sensing=read_ddc_cache_local(cacheFile,ddcMeta);
ddcMeta.nProcessSamples=numel(sensing);
assert(timingLength==numel(sensing),'AWG and echo sample counts differ.');
ddcMeta.timing=timingMeta;

if numel(sensing) < 2*Nperiod
    error('The coherent-backscatter DDC record is too short.');
end

%% Locate complete CP blocks on the fitted clock
assert(clock.sourceColumn==4);
sampleScale=clock.sampleScale;
D=round(cfg.frameGuardSec*cfg.FsProcess_Hz);
% Keep the same edge margin for every record before selecting full blocks.
[frameStarts,blockIdsZeroBased,blockNumbers,awgStarts]=cp_awg_grid_local( ...
    clock,cfg.awgToSensingDelaySamples,D,numel(sensing),Nperiod,Nblock,tx.superframeBlocks);
if isfinite(cfg.maximumFramesToProcess)
    keep=1:min(numel(frameStarts),max(1,round(cfg.maximumFramesToProcess)));
    frameStarts=frameStarts(keep);blockIdsZeroBased=blockIdsZeroBased(keep);blockNumbers=blockNumbers(keep);awgStarts=awgStarts(keep);
end
nFrame=numel(frameStarts);assert(nFrame>=cfg.minimumFrames,'Too few complete AWG-clock blocks.');
slowTime_s=(double(frameStarts(:))-double(frameStarts(1)))/cfg.FsProcess_Hz;
cfg.timestamp=struct('sourceColumn',4,'source','AWG_TAP_COMMON_AFFINE_CLOCK', ...
    'originAwgSample',awgStarts(1),'txBlockNumber',blockNumbers,'txBlockIdZeroBased',blockIdsZeroBased, ...
    'awgFrameStartSample',awgStarts,'returnFrameStartSample',frameStarts, ...
    'fixedReferenceGuardSamples',D,'blockPeriod_s',Nperiod*sampleScale/cfg.FsProcess_Hz, ...
    'sampleCoordinate','ONE_BASED_PROCESSED_DSO_GRID_WITH_FILTER_LATENCY');
% The phase difference between the echoed prefix and its matching tail
% estimates the carrier offset without changing the block timing.
[matCfoHz,matCfoPerFrameHz]=cp_awg_field_cfo_local(sensing,frameStarts, ...
    Nblock,Nfft,Lcp,cpSyncLength,sampleScale,0,cfg);
% Discard the copied prefix as in Eq. (30). The FFT of the retained
% samples yields Z_p[k] for the circular model in Eqs. (34) and (39).
Yorg=complex(zeros(Nfft,nFrame,'single'));
for k=1:nFrame
    y=cp_awg_corrected_block_local(sensing,frameStarts(k),Nblock,sampleScale,matCfoHz,cfg.FsProcess_Hz);
    Yorg(:,k)=single(fft(y(Lcp+1:Lcp+Nfft),Nfft)/sqrt(Nfft));
end
% Match each block ID to its own saved TX spectrum and form Q_p[k]
% on the reconstruction grid as defined in Eq. (35).
QidealFrames=single(build_ideal_spectra_process_local(tx,blockIdsZeroBased,processP,processQ,Nfft));
fprintf('Common column-4 AWG clock: SFO %+.5f ppm; epoch %.4f samples; RMS %.4f samples.\n', ...
    clock.sfo_ppm,clock.epochSample,clock.fitRmsSamples);
fprintf('AWG -> echo hardware offset %.4f samples (calibrated: %d); MAT echo-only CFO %+.6f Hz.\n', ...
    cfg.awgToSensingDelaySamples,cfg.awgToSensingDelayCalibrated,matCfoHz);

syncDiag=struct('clock',clock,'timestamp',cfg.timestamp, ...
    'timingSourceColumn',4,'sensingSourceColumn',2,'referenceSource','TX_MAT', ...
    'awgToSensingDelaySamples',cfg.awgToSensingDelaySamples, ...
    'absoluteFiberZeroCalibrated',cfg.awgToSensingDelayCalibrated, ...
    'commonCfoOrg_Hz',matCfoHz,'matCfoSourceColumn',2,'cfoOrgPerFrame_Hz',matCfoPerFrameHz);
clear sensing y;

%% Reconstruct the channel and recover gauge phase
zChannel_m=(0:min(Mcell,Nfft)-1).'*dz+cfg.distanceOffset_m;
gaugeSamples=max(1,round(cfg.gaugeLength_m/dz));
assert(gaugeSamples<numel(zChannel_m),'Gauge exceeds reconstructed channel.');
zGaugeAll_m=zChannel_m(1:end-gaugeSamples)+gaugeSamples*dz/2;
subbandMasks=make_rvs_masks_v2_local(activeMask,cfg.rvsNumSubbands, ...
    cfg.rvsSubbandFraction,cfg.rvsIncludeFullBand);
fdeRegularizationShape=ones(Nfft,1);
commonTimeBreaks=[true;diff(double(slowTime_s(:)))>1.5*median(diff(double(slowTime_s(:))))];
[Hbranch,fdeDiag]=estimate_cp_channel_local(Yorg,QidealFrames,activeMask,fdeRegularizationShape,cfg);
clear Yorg;
[validObservationMask,frameQuality]=observation_mask_local( ...
    Hbranch,numel(zChannel_m),fdeDiag,cfg);
validPairs=validObservationMask(1:end-1)&validObservationMask(2:end)&~commonTimeBreaks(2:end);
splitObservationIndex=min(max(floor(cfg.frequencyTrainingFraction*nFrame),2),nFrame-1);
trainingIndices=find(validObservationMask & (1:nFrame).'<=splitObservationIndex);
noiseCovariance=fixed_frequency_fde_noise_covariance_local( ...
    QidealFrames,activeMask,fdeRegularizationShape,trainingIndices,subbandMasks,cfg);
clear QidealFrames;
branch=reconstruct_phase_local(Hbranch,zChannel_m,zGaugeAll_m,gaugeSamples, ...
    subbandMasks,slowTime_s,validObservationMask,tx,cfg,trainingIndices,noiseCovariance);
branch.name='IDEAL_TX_OPTICAL_FIELD';
branch.available=true;branch.failureReason='';
branch.fde=fdeDiag;
branch.commonFrameQuality=frameQuality;
branch.estimatorPassed=mean(validPairs)>=cfg.minimumValidAdjacentPairFraction;
branch.phaseBreakBefore=commonTimeBreaks;
if cfg.saveFrequencyResponseMatrix,branch.Hframes=Hbranch;end
clear Hbranch;
fprintf('Valid snapshots %d/%d; phase domain %.2f..%.2f m, %d native bins\n', ...
    nnz(validObservationMask),nFrame,branch.zGauge_m(1),branch.zGauge_m(end),numel(branch.zGauge_m));
g=branch.phaseReliability;
fprintf('Static weak-bin rejection: %d/%d (%.6f%%); unavailable bins %d\n', ...
    g.rejectedWeakBinCount,g.sortableBinCount,100*g.actualRejectFractionOfSortableBins,g.unavailableBinCount);
fprintf('Wrapped-increment gate: >= %.6f pi; rejected %d/%d eligible connections, %d endpoint samples (both sides).\n', ...
    g.maximumWrappedIncrement_rad/pi,g.rejectedAdjacentPairCount,g.eligibleAdjacentPairCount,g.transitionRejectedSampleCount);
zGauge_m=branch.zGauge_m;

%% Locate the vibration and report the selected gauge trace
[branches,evaluation]=evaluate_phase_local(branch,zGauge_m,slowTime_s,cfg);
clear branch;
summary=write_das_outputs_local(branches,evaluation,zGauge_m,slowTime_s,cfg,pathStem);
result=struct('inputCsv',cfg.inputCsv,'txReferenceFile',cfg.txReferenceFile, ...
    'channelEstimator','CP_PREFIX_REMOVAL_AND_REGULARIZED_FREQUENCY_DOMAIN_INVERSION', ...
    'branches',branches,'slowTime_s',slowTime_s,'zChannel_m',zChannel_m,'zGauge_m',zGauge_m, ...
    'sync',syncDiag,'ddc',ddcMeta,'timestamp',cfg.timestamp, ...
    'evaluation',evaluation,'summary',summary, ...
    'signalDomain','COMPLEX_AC_OPTICAL_FIELD','timingSourceColumn',4, ...
    'sensingSourceColumn',2,'referenceSource','TX_MAT','referenceUsesMagnitudeSquared',false);
if cfg.saveResultMat
    save(fullfile(cfg.outputDir,'MAT_result.mat'),'result','cfg','-v7.3');
end
figureHandles=[];
if cfg.makeFigures,figureHandles=plot_das_local(branches,zGauge_m,slowTime_s,evaluation,cfg);end
fprintf('Completed CP-DMT sensing using the original TX reference.\n');

%% Timing and acquisition helpers
function [starts,ids,numbers,awgStarts]=cp_awg_grid_local(clock,echoOffset,fixedGuard,nSamples,Nperiod,Nblock,nIds)
    scale=clock.sampleScale;yOrigin=clock.epochSample+echoOffset;
    origin=clock.epochSample;
    lo=max((2-yOrigin)/scale,(2-origin)/scale+fixedGuard);
    hi=min((nSamples-2-yOrigin)/scale-(Nblock-1), ...
        (nSamples-2-origin)/scale-(Nblock-1)-fixedGuard);
    numbers=(ceil(lo/Nperiod):floor(hi/Nperiod)).';
    starts=yOrigin+numbers*Nperiod*scale;
    awgStarts=origin+numbers*Nperiod*scale;ids=mod(numbers,nIds);
end

function x=cp_awg_corrected_block_local(signal,start,n,scale,cfo,Fs)
    x=double(sample_fractional_block_local(signal,start,0,n,scale));
    t=(start+(0:n-1).'*scale-1)/Fs;
    x=x.*exp(-1j*2*pi*cfo*t);
end

function [common,perFrame]=cp_awg_field_cfo_local(q,starts,Nblock,Nfft,Lcp,nCopy,scale,coarse,cfg)
    perFrame=zeros(numel(starts),1);
    if ~cfg.enableCommonCfoCorrection,common=0;return;end
    rows=max(1,Lcp-nCopy+1):Lcp;
    for k=1:numel(starts)
        block=cp_awg_corrected_block_local(q,starts(k),Nblock,scale,coarse,cfg.FsProcess_Hz);
        c=sum(block(Nfft+rows).*conj(block(rows)));
        perFrame(k)=coarse+angle(c)*cfg.FsProcess_Hz/(2*pi*Nfft*scale);
    end
    center=median(perFrame);spread=1.4826*median(abs(perFrame-center))+eps;
    good=isfinite(perFrame)&abs(perFrame-center)<=max(5,4*spread);
    assert(any(good),'No usable field CP CFO observations.');common=median(perFrame(good));
end

function count=cp_seek_four_column_data_local(fid,sourceColumn)
% Column 3 is skipped entirely: arbitrary text/NaN/Inf there cannot affect DAS.
    count=0;
    while true
        position=ftell(fid);line=fgetl(fid);
        assert(ischar(line),'No four-column CSV samples found.');
        parts=strsplit(strtrim(line),',','CollapseDelimiters',false);
        if numel(parts)==4
            value=str2double(parts{sourceColumn});
            numeric=~isnan(value)||strcmpi(strtrim(parts{sourceColumn}),'NaN');
            if numeric
                assert(isfinite(value),'Nonfinite sample in selected column %d.',sourceColumn);
                fseek(fid,position,'bof');return;
            end
        elseif numel(parts)>=2 && isfinite(str2double(parts{1}))
        error('Expected a four-column capture with echo in column 2 and timing in column 4.');
        end
        count=count+1;assert(count<=1000,'No data within the CSV header scan.');
    end
end

function key = make_path_safe_stem_local(stem,maximumPrefixCharacters)
    stem = char(stem);
    sanitized = regexprep(stem,'[^A-Za-z0-9_-]','_');
    if isempty(sanitized), sanitized = 'record'; end
    if numel(sanitized) <= maximumPrefixCharacters
        key = sanitized;
        return;
    end
    bytes = unicode2native(stem,'UTF-8');
    checksum = crc32_java_rx_local(uint8(bytes));
    key = sprintf('%s_%08X',sanitized(1:maximumPrefixCharacters),checksum);
end

function [meta,cacheFile] = build_ddc_cache_local( ...
        inputCsv,cacheFile,metaFile,cfg,tx)
    sourceInfo = dir(inputCsv);
    if isempty(sourceInfo)
        error('Cannot find DSO CSV: %s',inputCsv);
    end
    if cfg.reuseDdcCache && exist(cacheFile,'file')==2 && exist(metaFile,'file')==2
        old = load(metaFile,'meta');
        if isfield(old,'meta') && cache_metadata_matches_v2_local( ...
                old.meta,cacheFile,inputCsv,sourceInfo,cfg,tx)
            meta = old.meta;
            fprintf('Reusing 500-MSa/s DDC cache: %s\n',cacheFile);
            return;
        end
    end

    fprintf('Streaming CSV column %d to 500-MSa/s complex cache...\n',cfg.ddcSourceColumn);
    [rfSos,rfGain,rfDiag] = design_rf_bandpass_local(cfg,tx);
    [b,ddcDiag] = design_ddc_fir_local(cfg);
    [carrierSos,carrierGain,carrierDiag] = ...
        design_dco_carrier_rejection_local(cfg);
    b = single(b(:));
    rfState = zeros(2,size(rfSos,1));
    ddcState = complex(zeros(numel(b)-1,1,'single'));
    carrierState = zeros(2,size(carrierSos,1));

    fidIn = fopen(inputCsv,'rb');
    if fidIn < 0
        error('Cannot open input CSV: %s',inputCsv);
    end
    fidOut = fopen(cacheFile,'w','ieee-le');
    if fidOut < 0
        fclose(fidIn);
        error('Cannot open DDC cache: %s',cacheFile);
    end
    cleanupIn = onCleanup(@() fclose_if_open_local(fidIn));
    cleanupOut = onCleanup(@() fclose_if_open_local(fidOut));

    headerLinesSkipped=cp_seek_four_column_data_local(fidIn,cfg.ddcSourceColumn);

    rawOffset = 0;
    nComplex = 0;
    rawSum = 0;
    rawPower = 0;
    rawMin = Inf;
    rawMax = -Inf;
    omega = -2*pi*cfg.digitalIf_Hz/cfg.FsAdc_Hz;
    nextProgress = 10e6;

    assert(cfg.ddcSourceColumn==2,'DAS echoes must come from column 2.');
    while true
        raw = read_csv_column_local(fidIn,'%*s%f%*s%*s',cfg.csvBlockRows);
        if isempty(raw), break; end
        nThis = numel(raw);
        rawSum = rawSum+sum(raw);
        rawPower = rawPower+sum(raw.^2);
        rawMin = min(rawMin,min(raw));
        rawMax = max(rawMax,max(raw));

        if cfg.enableRxRfBandpass
            [rf,rfState] = filter_sos_block_local( ...
                raw,rfSos,rfGain,rfState);
        else
            rf = raw;
        end
        n = rawOffset+(0:nThis-1).';
        lo = single(exp(1j*omega*n));
        z = 2*single(rf).*lo;
        [z,ddcState] = filter(b,1,z,ddcState);
        if cfg.enableDcoCarrierRejection
            [z,carrierState] = filter_sos_block_local( ...
                z,carrierSos,carrierGain,carrierState);
        end
        firstPick = 1+mod(-rawOffset,cfg.ddcDecimation);
        y = z(firstPick:cfg.ddcDecimation:end);
        if cfg.conjugateSelectedUpperBeat
            y = conj(y);
        end
        packed = [real(y).';imag(y).'];
        assert(fwrite(fidOut,packed,'single')==numel(packed),'Incomplete return cache write.');

        rawOffset = rawOffset+nThis;
        nComplex = nComplex+numel(y);
        if rawOffset >= nextProgress
            fprintf('  parsed %.3f ms (%d raw rows)\n', ...
                rawOffset/cfg.FsAdc_Hz*1e3,rawOffset);
            nextProgress = nextProgress+10e6;
        end
    end
    clear cleanupIn cleanupOut;

    meta = struct();
    meta.sourceFile = inputCsv;
    meta.sourceBytes = sourceInfo.bytes;
    meta.sourceDatenum = sourceInfo.datenum;
    meta.headerLinesSkipped = headerLinesSkipped;
    meta.rawRows = rawOffset;
    meta.nComplexSamples = nComplex;
    meta.sourceColumn = cfg.ddcSourceColumn;
    meta.cacheLayoutVersion = cfg.ddcCacheLayoutVersion;
    meta.FsAdc_Hz = cfg.FsAdc_Hz;
    meta.FsOut_Hz = cfg.FsCache_Hz;
    meta.ddcDecimation = cfg.ddcDecimation;
    meta.digitalIf_Hz = cfg.digitalIf_Hz;
    meta.enableRxRfBandpass = cfg.enableRxRfBandpass;
    meta.rfPassbandRipple_dB = cfg.rfPassbandRipple_dB;
    meta.rfStopbandAttenuation_dB = cfg.rfStopbandAttenuation_dB;
    meta.ddcFirOrder = cfg.ddcFirOrder;
    meta.ddcPassbandEdge_Hz = cfg.ddcPassbandEdge_Hz;
    meta.ddcStopbandEdge_Hz = cfg.ddcStopbandEdge_Hz;
    meta.ddcFirCutoff_Hz = cfg.ddcFirCutoff_Hz;
    meta.ddcKaiserBeta = cfg.ddcKaiserBeta;
    meta.selectedBeatBand_Hz = tx.selectedAomBeatBand_Hz;
    meta.rfPassband_Hz = cfg.rfPassband_Hz;
    meta.rfStopband_Hz = cfg.rfStopband_Hz;
    meta.dcoCarrierStopbandEdge_Hz = cfg.dcoCarrierStopbandEdge_Hz;
    meta.dcoCarrierPassbandEdge_Hz = cfg.dcoCarrierPassbandEdge_Hz;
    meta.enableDcoCarrierRejection = cfg.enableDcoCarrierRejection;
    meta.dcoCarrierStopbandAttenuation_dB = ...
        cfg.dcoCarrierStopbandAttenuation_dB;
    meta.dcoCarrierPassbandRipple_dB = cfg.dcoCarrierPassbandRipple_dB;
    meta.conjugateSelectedUpperBeat = cfg.conjugateSelectedUpperBeat;
    meta.rawMean = rawSum/max(rawOffset,1);
    meta.rawRms = sqrt(rawPower/max(rawOffset,1));
    meta.rawMin = rawMin;
    meta.rawMax = rawMax;
    meta.rfFilter = rfDiag;
    meta.ddcFilter = ddcDiag;
    meta.dcoCarrierFilter = carrierDiag;
    save(metaFile,'meta');

    cacheInfo = dir(cacheFile);
    if isempty(cacheInfo) || cacheInfo.bytes ~= 8*nComplex
        error('DDC cache byte count is inconsistent.');
    end
end

function valid = cache_metadata_matches_v2_local( ...
        m,cacheFile,inputCsv,sourceInfo,cfg,tx)
    cacheInfo = dir(cacheFile);
    valid = isfield(m,'sourceFile') && strcmp(m.sourceFile,inputCsv) && ...
        isfield(m,'sourceBytes') && m.sourceBytes == sourceInfo.bytes && ...
        isfield(m,'sourceDatenum') && m.sourceDatenum == sourceInfo.datenum && ...
        isfield(m,'cacheLayoutVersion') && ...
        m.cacheLayoutVersion == cfg.ddcCacheLayoutVersion && ...
        isfield(m,'FsAdc_Hz') && m.FsAdc_Hz == cfg.FsAdc_Hz && ...
        isfield(m,'FsOut_Hz') && m.FsOut_Hz == cfg.FsCache_Hz && ...
        isfield(m,'ddcDecimation') && ...
        m.ddcDecimation == cfg.ddcDecimation && ...
        isfield(m,'digitalIf_Hz') && m.digitalIf_Hz == cfg.digitalIf_Hz && ...
        isfield(m,'enableRxRfBandpass') && ...
        m.enableRxRfBandpass == cfg.enableRxRfBandpass && ...
        isfield(m,'rfPassbandRipple_dB') && ...
        m.rfPassbandRipple_dB == cfg.rfPassbandRipple_dB && ...
        isfield(m,'rfStopbandAttenuation_dB') && ...
        m.rfStopbandAttenuation_dB == cfg.rfStopbandAttenuation_dB && ...
        isfield(m,'ddcFirOrder') && m.ddcFirOrder == cfg.ddcFirOrder && ...
        isfield(m,'ddcPassbandEdge_Hz') && ...
        m.ddcPassbandEdge_Hz == cfg.ddcPassbandEdge_Hz && ...
        isfield(m,'ddcStopbandEdge_Hz') && ...
        m.ddcStopbandEdge_Hz == cfg.ddcStopbandEdge_Hz && ...
        isfield(m,'ddcFirCutoff_Hz') && ...
        m.ddcFirCutoff_Hz == cfg.ddcFirCutoff_Hz && ...
        isfield(m,'ddcKaiserBeta') && ...
        m.ddcKaiserBeta == cfg.ddcKaiserBeta && ...
        isfield(m,'rfPassband_Hz') && isequal(m.rfPassband_Hz,cfg.rfPassband_Hz) && ...
        isfield(m,'rfStopband_Hz') && isequal(m.rfStopband_Hz,cfg.rfStopband_Hz) && ...
        isfield(m,'dcoCarrierStopbandEdge_Hz') && ...
        m.dcoCarrierStopbandEdge_Hz == cfg.dcoCarrierStopbandEdge_Hz && ...
        isfield(m,'dcoCarrierPassbandEdge_Hz') && ...
        m.dcoCarrierPassbandEdge_Hz == cfg.dcoCarrierPassbandEdge_Hz && ...
        isfield(m,'enableDcoCarrierRejection') && ...
        m.enableDcoCarrierRejection == cfg.enableDcoCarrierRejection && ...
        isfield(m,'dcoCarrierStopbandAttenuation_dB') && ...
        m.dcoCarrierStopbandAttenuation_dB == ...
        cfg.dcoCarrierStopbandAttenuation_dB && ...
        isfield(m,'dcoCarrierPassbandRipple_dB') && ...
        m.dcoCarrierPassbandRipple_dB == cfg.dcoCarrierPassbandRipple_dB && ...
        isfield(m,'conjugateSelectedUpperBeat') && ...
        m.conjugateSelectedUpperBeat == cfg.conjugateSelectedUpperBeat && ...
        isfield(m,'selectedBeatBand_Hz') && ...
        isequal(m.selectedBeatBand_Hz,tx.selectedAomBeatBand_Hz) && ...
        isfield(m,'sourceColumn') && m.sourceColumn == cfg.ddcSourceColumn && ...
        ~isempty(cacheInfo) && cacheInfo.bytes == 8*m.nComplexSamples;
end

function sensing = read_ddc_cache_local(cacheFile,meta)
    fid = fopen(cacheFile,'r','ieee-le');
    if fid < 0
        error('Cannot open DDC cache: %s',cacheFile);
    end
    cleanup = onCleanup(@() fclose(fid));
    % Unpack the interleaved I/Q in blocks so the full packed array and
    % the resampled signal never need to reside in memory together.
    sensingCache = complex(zeros(meta.nComplexSamples,1,'single'));
    for first = 1:2^18:meta.nComplexSamples
        n = min(2^18,meta.nComplexSamples-first+1);
        packed = fread(fid,[2 n],'single=>single');
        assert(numel(packed)==2*n,'DDC cache ended prematurely.');
        sensingCache(first:first+n-1) = complex(packed(1,:).',packed(2,:).');
    end
    sensing = single(resample(sensingCache,4,5));
end

function [sos,gain,diagOut] = design_rf_bandpass_local(cfg,tx)
    Wp = cfg.rfPassband_Hz/(cfg.FsAdc_Hz/2);
    Ws = cfg.rfStopband_Hz/(cfg.FsAdc_Hz/2);
    if ~cfg.enableRxRfBandpass
        sos = [1 0 0 1 0 0];
        gain = 1;
        order = 0;
    else
        [order,Wn] = ellipord(Wp,Ws,cfg.rfPassbandRipple_dB, ...
            cfg.rfStopbandAttenuation_dB);
        [z,p,k] = ellip(order,cfg.rfPassbandRipple_dB, ...
            cfg.rfStopbandAttenuation_dB,Wn,'bandpass');
        [sos,gain] = zp2sos(z,p,k);
    end
    [response,frequency] = evaluate_sos_local( ...
        sos,gain,262144,cfg.FsAdc_Hz);
    magnitudeDb = 20*log10(max(abs(response),realmin('double')));
    occupied = frequency >= tx.selectedAomBeatBand_Hz(1) & ...
        frequency <= tx.selectedAomBeatBand_Hz(2);
    carrierAttenuationDb = -interp1(frequency,magnitudeDb, ...
        cfg.aomShift_Hz,'linear','extrap');
    occupiedRippleDb = max(magnitudeDb(occupied))-min(magnitudeDb(occupied));
    if cfg.enableRxRfBandpass && occupiedRippleDb > 0.15
        error('DCO RF BPF response check failed (occupied ripple %.3f dB).', ...
            occupiedRippleDb);
    end
    diagOut = struct('prototypeOrder',order,'sos',sos,'gain',gain, ...
        'occupiedRipple_dB',occupiedRippleDb, ...
        'carrierAttenuation_dB',carrierAttenuationDb);
end

function [response,frequency] = evaluate_sos_local(sos,gain,n,Fs)
    response = [];
    frequency = [];
    for section = 1:size(sos,1)
        [thisResponse,thisFrequency] = freqz( ...
            sos(section,1:3),sos(section,4:6),n,Fs);
        if section == 1
            response = gain*thisResponse;
            frequency = thisFrequency;
        else
            response = response.*thisResponse;
        end
    end
end

function [sos,gain,diagOut] = design_dco_carrier_rejection_local(cfg)
    if ~cfg.enableDcoCarrierRejection
        sos = [1 0 0 1 0 0];
        gain = 1;
        diagOut = struct('enabled',false,'prototypeOrder',0, ...
            'stopbandAttenuation_dB',0,'passbandRipple_dB',0);
        return;
    end
    Wp = cfg.dcoCarrierPassbandEdge_Hz/(cfg.FsAdc_Hz/2);
    Ws = cfg.dcoCarrierStopbandEdge_Hz/(cfg.FsAdc_Hz/2);
    [order,Wn] = ellipord(Wp,Ws,cfg.dcoCarrierPassbandRipple_dB, ...
        cfg.dcoCarrierStopbandAttenuation_dB);
    [z,p,k] = ellip(order,cfg.dcoCarrierPassbandRipple_dB, ...
        cfg.dcoCarrierStopbandAttenuation_dB,Wn,'high');
    [sos,gain] = zp2sos(z,p,k);
    [response,frequency] = evaluate_sos_local( ...
        sos,gain,262144,cfg.FsAdc_Hz);
    magnitudeDb = 20*log10(max(abs(response),realmin('double')));
    stop = frequency <= cfg.dcoCarrierStopbandEdge_Hz;
    pass = frequency >= cfg.dcoCarrierPassbandEdge_Hz & ...
        frequency <= cfg.awgTimingLowpassCutoff_Hz;
    stopAttenuation = -max(magnitudeDb(stop));
    passRipple = max(magnitudeDb(pass))-min(magnitudeDb(pass));
    if stopAttenuation < 70 || passRipple > 0.20
        error(['DCO carrier-rejection response failed (stop %.2f dB, ', ...
            'pass ripple %.3f dB).'],stopAttenuation,passRipple);
    end
    diagOut = struct('enabled',true,'prototypeOrder',order, ...
        'stopbandEdge_Hz',cfg.dcoCarrierStopbandEdge_Hz, ...
        'passbandEdge_Hz',cfg.dcoCarrierPassbandEdge_Hz, ...
        'stopbandAttenuation_dB',stopAttenuation, ...
        'passbandRipple_dB',passRipple);
end

function [y,state] = filter_sos_block_local(x,sos,gain,state)
    y = double(x(:));
    for section = 1:size(sos,1)
        [y,state(:,section)] = filter(sos(section,1:3), ...
            sos(section,4:6),y,state(:,section));
    end
    y = gain*y;
    if any(~isfinite(y))
        error('RF bandpass generated non-finite samples.');
    end
end

function [b,diagOut] = design_ddc_fir_local(cfg)
    b = fir1(cfg.ddcFirOrder,cfg.ddcFirCutoff_Hz/(cfg.FsAdc_Hz/2), ...
        'low',kaiser(cfg.ddcFirOrder+1,cfg.ddcKaiserBeta),'scale');
    [response,omega] = freqz(single(b(:)),1,262144);
    frequency = omega/(2*pi)*cfg.FsAdc_Hz;
    responseDb = 20*log10(max(abs(response),realmin('double')));
    passband = frequency <= cfg.ddcPassbandEdge_Hz;
    stopband = frequency >= cfg.ddcStopbandEdge_Hz;
    rippleDb = max(responseDb(passband))-min(responseDb(passband));
    attenuationDb = -max(responseDb(stopband));
    if rippleDb > 0.03 || attenuationDb < 90
        error('DDC FIR response check failed (ripple %.4f, stop %.2f dB).', ...
            rippleDb,attenuationDb);
    end
    diagOut = struct('order',cfg.ddcFirOrder, ...
        'passbandEdge_Hz',cfg.ddcPassbandEdge_Hz, ...
        'stopbandEdge_Hz',cfg.ddcStopbandEdge_Hz, ...
        'passbandRipple_dB',rippleDb, ...
        'stopbandAttenuation_dB',attenuationDb, ...
        'groupDelayInputSamples',cfg.ddcFirOrder/2);
end

function startModulo = ...
        estimate_cp_modulo_v4_local(q,Nperiod,Nfft,Lcp,syncLength,maxFrames)
    nFrame = min(maxFrames,floor((numel(q)-Nfft)/Nperiod));
    if nFrame < 2, error('Not enough blocks for CP acquisition.'); end
    n = nFrame*Nperiod;
    Q0 = reshape(q(1:n),Nperiod,nFrame);
    Q1 = reshape(q(1+Nfft:n+Nfft),Nperiod,nFrame);
    % Do not use circshift within each folded column: a variable payload on
    % the next block is not equal to the previous column at its wrap point.
    product = mean(conj(double(Q0)).*double(Q1),2);
    e0 = mean(abs(double(Q0)).^2,2);
    e1 = mean(abs(double(Q1)).^2,2);
    numerator = circular_backward_sum_v2_local(product,syncLength);
    denominator0 = circular_backward_sum_v2_local(e0,syncLength);
    denominator1 = circular_backward_sum_v2_local(e1,syncLength);
    correlationAtEnd = abs(numerator).^2./(denominator0.*denominator1+eps);
    candidate = (1:Nperiod).';
    endIndex = mod(candidate+Lcp-2,Nperiod)+1;
    metric = real(correlationAtEnd(endIndex));
    [~,startModulo] = max(metric);
end

function [bestStart,bestMetric] = refine_cp_start_v4_local( ...
        q,predicted,Nfft,Lcp,syncLength,span)
    candidates = (predicted-span:predicted+span).';
    firstProduct = candidates(1)+Lcp-syncLength;
    lastProduct = candidates(end)+Lcp-1;
    if firstProduct < 1 || lastProduct+Nfft > numel(q)
        error('Local CP-refinement interval is outside the record.');
    end
    a = double(q(firstProduct:lastProduct));
    b = double(q(firstProduct+Nfft:lastProduct+Nfft));
    product = conj(a).*b;
    kernel = ones(syncLength,1);
    numerator = conv(product,kernel,'valid');
    denominator0 = conv(abs(a).^2,kernel,'valid');
    denominator1 = conv(abs(b).^2,kernel,'valid');
    score = abs(numerator).^2./(denominator0.*denominator1+eps);
    [bestMetric,index] = max(score);
    bestStart = candidates(index);
end

function Xframes = build_ideal_spectra_process_local(tx,blockIds,p,q,Nfft)
    % The saved XopticalFieldBlocksBB represents the known field modulation.
    % Resample each useful symbol cyclically before taking its DFT (Eqs. (28), (35)).
    blockIds = double(blockIds(:));
    Xframes = complex(zeros(Nfft,numel(blockIds)));
    for frameIndex = 1:numel(blockIds)
        blockIndex = mod(round(blockIds(frameIndex)),tx.superframeBlocks)+1;
        Xbb = double(tx.XopticalFieldBlocksBB(:,blockIndex));
        usefulBB = ifft(Xbb,tx.NfftBB)*sqrt(tx.NfftBB);
        useful = resample_cyclic_sequence_local(usefulBB,p,q,1280);
        useful = fit_length_local(useful,Nfft);
        Xframes(:,frameIndex) = fft(useful,Nfft)/sqrt(Nfft);
    end
end

function [bestStart,bestMetric] = refine_known_dmt_start_v3_local( ...
        q,predictedStart,Lcp,knownFragment,refineSpan)
    predictedStart = round(predictedStart);
    knownFragment = knownFragment(:);
    nKnown = numel(knownFragment);
    first = predictedStart-refineSpan+Lcp;
    last = predictedStart+refineSpan+Lcp+nKnown-1;
    if first < 1 || last > numel(q)
        error('Known-DMT local synchronization window is outside the record.');
    end
    segment = double(q(first:last));
    nFft = 2^nextpow2(numel(segment)+nKnown-1);
    fullCorrelation = ifft(fft(segment,nFft).* ...
        fft(conj(flipud(double(knownFragment))),nFft));
    correlation = fullCorrelation(nKnown:numel(segment));
    cumulativeEnergy = [0;cumsum(abs(segment).^2)];
    dataEnergy = cumulativeEnergy(nKnown+1:end)- ...
        cumulativeEnergy(1:end-nKnown);
    referenceEnergy = sum(abs(double(knownFragment)).^2)+eps;
    metric = abs(correlation).^2./(referenceEnergy*dataEnergy+eps);
    [bestMetric,bestIndex] = max(metric);
    bestStart = predictedStart-refineSpan+bestIndex-1;
end

function bins = frequency_to_fft_bins_local(frequency,Fs,N)
    bins = mod(round(double(frequency)/Fs*N),N)+1;
end

function value = crc32_java_rx_local(bytes)
    object = java.util.zip.CRC32;
    object.update(typecast(uint8(bytes(:)),'int8'));
    value = uint32(object.getValue());
end

function sums = circular_backward_sum_v2_local(x,L)
    x = x(:);
    N = numel(x);
    L = min(N,max(1,round(L)));
    doubled = [x;x];
    cumulative = [0;cumsum(doubled)];
    starts = ((N-L+1):(2*N-L)).';
    sums = cumulative(starts+L)-cumulative(starts);
end

function masks = make_rvs_masks_v2_local( ...
        activeMask,numSubbands,subbandFraction,includeFullBand)
    activeMask = logical(activeMask(:));
    Nfft = numel(activeMask);
    activeShift = fftshift(activeMask);
    activeIndex = find(activeShift);
    if isempty(activeIndex)
        error('No active DMT subcarriers are available for V2 RVS.');
    end
    masks = {};
    if includeFullBand
        % View 1 is the complete occupied aperture.  It independently forms
        % h_full -> g_full -> d_full and participates inside RVS together
        % with the overlapping subbands; it is not appended after fusion.
        masks{end+1} = double(activeMask);
    end
    nActive = numel(activeIndex);
    width = max(8,round(subbandFraction*nActive));
    halfWidth = max(4,(width-1)/2);
    low = min(activeIndex);
    high = max(activeIndex);
    centerLow = min(high,max(low,low+halfWidth));
    centerHigh = max(low,min(high,high-halfWidth));
    centers = linspace(centerLow,centerHigh,max(1,round(numSubbands)));
    bin = (1:Nfft).';
    for ii = 1:numel(centers)
        distance = abs(bin-centers(ii));
        maskShift = zeros(Nfft,1);
        inside = distance <= halfWidth;
        maskShift(inside) = 0.5*(1+cos(pi*distance(inside)/halfWidth));
        maskShift(~activeShift) = 0;
        masks{end+1} = ifftshift(maskShift); %#ok<AGROW>
    end
end

function [Hframes,diagOut] = estimate_cp_channel_local( ...
        Yframes,Qframes,activeMask,regularizationShape,cfg)
    [N,nFrame] = size(Yframes);
    if ~isequal(size(Qframes),[N nFrame])
        error('FDE reference matrix size does not match the sensing FFT.');
    end
    regularizationShape = double(regularizationShape(:));
    if numel(regularizationShape) ~= N || ...
            any(~isfinite(regularizationShape(activeMask))) || ...
            any(regularizationShape(activeMask) <= 0)
        error('Invalid per-bin FDE regularization shape.');
    end
    Hframes = complex(zeros(N,nFrame,'single'));
    activeFraction = zeros(nFrame,1);
    closureNmseDb = zeros(nFrame,1);
    referencePowerMedian = zeros(nFrame,1);
    for frameIndex = 1:nFrame
        Q = double(Qframes(:,frameIndex));
        Y = double(Yframes(:,frameIndex));
        powerActive = abs(Q(activeMask)).^2;
        powerMedian = median(powerActive);
        % Eq. (40) inverts the known spectrum only on reliable active bins.
        % Leave the remaining bins at zero to limit noise amplification.
        valid = activeMask & abs(Q).^2 >= ...
            cfg.fdeActivePowerFloorRelative*powerMedian;
        lambda = cfg.fdeRegularizationRelative*powerMedian* ...
            regularizationShape;
        H = complex(zeros(N,1));
        H(valid) = conj(Q(valid)).*Y(valid)./ ...
            (abs(Q(valid)).^2+lambda(valid)+eps);
        Hframes(:,frameIndex) = single(H);
        closed = Q.*H;
        closureNmseDb(frameIndex) = 10*log10( ...
            sum(abs(Y(valid)-closed(valid)).^2)/ ...
            (sum(abs(Y(valid)).^2)+eps));
        activeFraction(frameIndex) = nnz(valid)/nnz(activeMask);
        referencePowerMedian(frameIndex) = powerMedian;
    end
    diagOut = struct('activeFraction',activeFraction, ...
        'closureNmse_dB',closureNmseDb, ...
        'referencePowerMedian',referencePowerMedian, ...
        'regularizationShape',single(regularizationShape), ...
        'closureIsIndependentValidation',false);
    % Q*H is self-consistency of this same regularized inverse, not an
    % independent validation of the physical channel or recovered phase.
end

function [validObservationMask,diagOut] = ...
        observation_mask_local( ...
        Hprimary,Mphysical,fdePrimary,cfg)
    % Gate observations by occupied bandwidth, reconstruction residual and
    % energy within the fiber. The vibration location is not part of this test.
    [Nfft,nFrame] = size(Hprimary);
    hAll = ifft(Hprimary,Nfft,1);
    mainEnergy = sum(abs(hAll(1:Mphysical,:)).^2,1).';
    if Mphysical < Nfft
        tailEnergy = sum(abs(hAll(Mphysical+1:end,:)).^2,1).'+eps;
    else
        tailEnergy = eps*ones(nFrame,1);
    end
    mainToTail_dB = 10*log10((mainEnergy+eps)./tailEnergy);
    clear hAll;

    activePass = fdePrimary.activeFraction(:) >= ...
        cfg.frameMinimumActiveFraction;
    closurePass = fdePrimary.closureNmse_dB(:) <= ...
        cfg.frameMaximumClosureNmse_dB;
    rangePass = mainToTail_dB >= cfg.frameMinimumMainToTail_dB;
    validObservationMask = activePass & closurePass & rangePass;

    diagOut = struct();
    diagOut.policy = ['PER_BRANCH_PREDECLARED_OBSERVATION_MASK_', ...
        'NO_VIBRATION_DEPENDENT_INPUTS'];
    diagOut.validObservationMask = validObservationMask;
    diagOut.validAdjacentPairMask = validObservationMask(1:end-1) & ...
        validObservationMask(2:end);
    diagOut.validObservationFraction = mean(validObservationMask);
    diagOut.validAdjacentPairFraction = mean( ...
        diagOut.validAdjacentPairMask);
    diagOut.mainToTail_dB = mainToTail_dB;
    diagOut.activePass = activePass;
    diagOut.closurePass = closurePass;
    diagOut.rangePass = rangePass;
end

function delete_fixed_view_cache_local(path)
    if exist(path,'file') == 2, delete(path); end
end

function noiseCovariance = fixed_frequency_fde_noise_covariance_local( ...
        Qframes,activeMask,regularizationShape,trainingIndices,masks,cfg)
    % Use exactly the inverse operator used by estimate_cp_channel_local,
    % averaged only over discovery observations; no frozen OFDM X is used.
    Nfft = size(Qframes,1);
    noiseShape = zeros(Nfft,1);
    if isempty(trainingIndices)
        error('No valid discovery frames remain for fixed frequency calibration.');
    end
    for frameIndex = trainingIndices(:).'
        Q = double(Qframes(:,frameIndex));
        powerMedian = median(abs(Q(activeMask)).^2);
        valid = activeMask & abs(Q).^2 >= ...
            cfg.fdeActivePowerFloorRelative*powerMedian;
        lambda = cfg.fdeRegularizationRelative*powerMedian* ...
            double(regularizationShape(:));
        inverseOperator = complex(zeros(Nfft,1));
        inverseOperator(valid) = conj(Q(valid))./ ...
            (abs(Q(valid)).^2+lambda(valid)+eps);
        noiseShape = noiseShape+abs(inverseOperator).^2;
    end
    noiseShape = noiseShape/numel(trainingIndices);
    maskMatrix = zeros(Nfft,numel(masks));
    for viewIndex = 1:numel(masks)
        maskMatrix(:,viewIndex) = double(masks{viewIndex}(:));
    end
    % MATLAB IFFT contributes 1/Nfft; upstream FFT noise has one common
    % unknown variance which cancels in the whitening normalization.
    noiseCovariance = maskMatrix'*bsxfun(@times,maskMatrix,noiseShape)/Nfft^2;
    noiseCovariance = (noiseCovariance+noiseCovariance')/2;
end

function y = resample_cyclic_sequence_local(x,p,q,padInput)
    x = x(:);
    padInput = min([padInput,numel(x)-1]);
    if mod(padInput*p,q) ~= 0
        padInput = padInput-mod(padInput*p,q)/p;
        padInput = floor(padInput);
    end
    extension = [x(end-padInput+1:end);x;x(1:padInput)];
    yExtended = resample(extension,p,q);
    padOutput = round(padInput*p/q);
    expected = round(numel(x)*p/q);
    y = yExtended(padOutput+1:padOutput+expected);
end

function z = sample_fractional_block_local( ...
        x,cycleOrigin,nominalOffset,nSamples,inputPerNominal)
    % Interpolate at the clock-corrected sample positions with a four-tap
    % cubic Lagrange interpolator, retaining the propagation delay.
    position = cycleOrigin+(nominalOffset+ ...
        (0:nSamples-1).')*inputPerNominal;
    center = floor(position);
    if center(1) < 2 || center(end)+2 > numel(x)
        error(['Fractional-resampling request is outside the captured ', ...
            'record (%.3f to %.3f samples).'],position(1),position(end));
    end
    mu = single(position-center);
    wMinus1 = -mu.*(mu-1).*(mu-2)/6;
    w0 = (mu+1).*(mu-1).*(mu-2)/2;
    w1 = -(mu+1).*mu.*(mu-2)/2;
    w2 = (mu+1).*mu.*(mu-1)/6;
    z = x(center-1).*wMinus1+x(center).*w0+ ...
        x(center+1).*w1+x(center+2).*w2;
    z = single(z(:));
end

function y = fit_length_local(x,nExpected)
    x = x(:);
    if numel(x) >= nExpected
        y = x(1:nExpected);
    else
        y = [x;zeros(nExpected-numel(x),1,'like',x)];
    end
end

function fclose_if_open_local(fid)
    if isnumeric(fid) && isscalar(fid) && fid >= 0
        try
            fclose(fid);
        catch
        end
    end
end

%% Frequency diversity and differential phase

function cache = dmtrev_build_view_cache_local( ...
        frequencyReader,masks,channelLength,nFrame,cachePath,precision)
% One IFFT per view for all frames. The view-major cache permits one
% contiguous read per view and distance block, independent of frame count.
% frequencyReader(frameIndices) returns the EXISTING channel spectrum.
    if nargin < 6 || isempty(precision), precision = 'single'; end
    assert(any(strcmp(precision,{'single','double'})),'Invalid cache precision.');
    assert(isa(frequencyReader,'function_handle') && iscell(masks) && ~isempty(masks));
    assert(channelLength > 0 && nFrame > 1);
    H = double(frequencyReader(1:nFrame));
    assert(size(H,2)==nFrame && size(H,1)>=channelLength, ...
        'Frequency reader must return [FFT bin, requested frame].');
    nFft = size(H,1); nView = numel(masks);
    fid = fopen(cachePath,'w','ieee-le');
    assert(fid>=0,'Cannot create frequency-view cache: %s',cachePath);
    try
        for view = 1:nView
            mask = double(masks{view}(:));
            assert(numel(mask)==nFft && all(isfinite(mask)));
        % Invert each masked spectrum to form a range-domain replica
        % using the IDFT in Eq. (41) before combining in Eq. (23).
            h = ifft(bsxfun(@times,H,mask),nFft,1);
            h = h(1:channelLength,:);
            count = fwrite(fid,[real(h.');imag(h.')],precision);
            assert(count==2*channelLength*nFrame,'Incomplete frequency-view cache write.');
        end
        fclose(fid);
    catch exception
        fclose(fid);
        if exist(cachePath,'file')==2, delete(cachePath); end
        rethrow(exception);
    end
    bytes = 4; if strcmp(precision,'double'), bytes = 8; end
    cache = struct('path',cachePath,'precision',precision,'bytesPerReal',bytes, ...
        'nDistance',channelLength,'nView',nView,'nFrame',nFrame, ...
        'layout','view_major__real_time_then_imag_time_by_distance', ...
        'expectedBytes',2*channelLength*nView*nFrame*bytes, ...
        'frequencyDecoderChanged',false,'spatialBinFusionApplied',false);
end

function H = dmtrev_read_view_cache_local(cache,rows,frameIndices)
    rows = double(rows(:).'); frameIndices = double(frameIndices(:).');
    assert(~isempty(rows) && all(diff(rows)==1) && ...
        rows(1)>=1 && rows(end)<=cache.nDistance);
    assert(~isempty(frameIndices) && all(frameIndices>=1 & frameIndices<=cache.nFrame));
    nr = numel(rows); nt = cache.nFrame;
    H = complex(zeros(nr,cache.nView,numel(frameIndices)));
    fid = fopen(cache.path,'r','ieee-le');
    assert(fid>=0,'Cannot read frequency-view cache.');
    readerCleanup = onCleanup(@()fclose(fid));
    for view = 1:cache.nView
        offset = 2*nt*((view-1)*cache.nDistance+rows(1)-1)*cache.bytesPerReal;
        assert(fseek(fid,offset,'bof')==0,'Cannot seek frequency-view cache.');
        [block,count] = fread(fid,[2*nt nr],[cache.precision '=>double']);
        assert(count==2*nt*nr,'Incomplete frequency-view cache read.');
        z = complex(block(frameIndices,:),block(nt+frameIndices,:)).';
        H(:,view,:) = reshape(z,nr,1,numel(frameIndices));
    end
end

function [phase,firstLoss] = dmtrev_unwrap_direct_gauge_local(G,t,validObs,breaks)
    % Eq. (25) unwraps slow-time phase within each reliable interval
    % and subtracts its first phase. Never bridge a rejected sample.
% Run offsets are intentionally unknown; no interpolation or integer-cycle repair.
    nr=size(G,1);nt=size(G,2);phase=nan(size(G));firstLoss=nan(nr,1);
    t=double(t(:));validObs=logical(validObs(:));breaks=logical(breaks(:));
    assert(numel(t)==nt&&numel(validObs)==nt&&numel(breaks)==nt);
    for row=1:nr
        good=validObs & isfinite(G(row,:)).' & abs(G(row,:)).'>realmin;
        bad=find(validObs & ~good,1);if ~isempty(bad),firstLoss(row)=bad;end
        runs=dmtrev_finite_segments_local(good,breaks);
        for run=1:size(runs,1)
            ix=runs(run,1):runs(run,2);value=unwrap(angle(G(row,ix)));
            phase(row,ix)=value-value(1);
        end
    end
end

function runs = dmtrev_finite_segments_local(valid,breaks)
    valid=logical(valid(:));breaks=logical(breaks(:));
    assert(numel(valid)==numel(breaks));
    starts=find(valid & [true;~valid(1:end-1)|breaks(2:end)]);
    stops=find(valid & [~valid(2:end)|breaks(2:end);true]);
    assert(numel(starts)==numel(stops));runs=[starts stops];
end

function [channel,info]=dmtrev_fixed_frequency_channel_segment_local(H,options)
    % Eq. (23) combines the replicas with a fixed vector at each distance.
    % Estimate it from the principal component after noise whitening.
[nr,nv,nt]=size(H);H=double(H);train=double(options.trainingIndices(:).');
assert(~isempty(train) && all(train>=1 & train<=nt));
noiseFactor=eye(nv);
if nv>1
    noiseShape=double(options.noiseCovariance);
    assert(isequal(size(noiseShape),[nv nv]) && all(isfinite(noiseShape),'all'));
    noiseShape=(noiseShape+noiseShape')/2;noiseScale=real(trace(noiseShape))/nv;
    assert(isfinite(noiseScale) && noiseScale>realmin);
    noiseShape=noiseShape/noiseScale;
    noiseShape=noiseShape+options.noiseRidgeRelative*eye(nv);
    noiseFactor=chol(noiseShape,'lower');
end
channel=complex(nan(nr,nt));coefficients=complex(zeros(nr,nv));
effective=nan(nr,1);completeCount=zeros(nr,1);
if nv==1
    channel=reshape(H,nr,nt);coefficients(:)=1;effective(:)=1;
    completeCount=sum(isfinite(channel(:,train)),2);
else
    for row=1:nr
        block=reshape(H(row,:,:),nv,nt);
        [v,diagnostic]=dmtrev_calibrate_vector_local(block(:,train),noiseFactor);
        completeCount(row)=diagnostic.completeFrameCount;
        if ~diagnostic.valid,continue;end
        matched=noiseFactor'\v;c=conj(matched)/sum(abs(matched));
        coefficients(row,:)=c.';effective(row)=1/sum(abs(c).^2);
        finite=isfinite(block);safe=block;safe(~finite)=0;
        used=abs(c)>0;value=sum(c.*safe,1);
        value(~all(finite|~used,1)|~isfinite(value))=complex(NaN,NaN);
        channel(row,:)=value;
    end
end
info=struct('coefficients',coefficients,'effectiveViewCount',effective, ...
    'trainingIndices',train,'trainingCompleteFrameCount',completeCount);
end

function [vector,info]=dmtrev_calibrate_vector_local(block,noiseFactor)
nv=size(block,1);finite=isfinite(block);safe=block;safe(~finite)=0;
validFrame=any(finite,1);counts=double(finite)*double(finite).';
inputScale=max(abs(safe),[],'all');
vector=complex(zeros(nv,1));
info=struct('pairCount',counts,'validFrameCount',nnz(validFrame), ...
    'completeFrameCount',nnz(all(finite,1)),'inputScale',inputScale, ...
    'negativeEigenMass',NaN,'eigenConcentration',NaN,'valid',false);
if ~isfinite(inputScale)||inputScale<=realmin,return;end
safe=safe/inputScale;covariance=(safe*safe')./max(counts,1);
covariance=(covariance+covariance')/2;
if ~all(isfinite(covariance),'all'),return;end
covariance=(noiseFactor\covariance)/noiseFactor';
covariance=(covariance+covariance')/2;
[V,L]=eig(covariance,'vector');L=real(L);
totalMagnitude=sum(abs(L));info.negativeEigenMass=sum(abs(L(L<0)))/max(totalMagnitude,realmin);
positive=max(L,0);[largest,index]=max(positive);
if ~isfinite(largest)||largest<=realmin,return;end
% Eigenvectors are unchanged by clipping negative covariance eigenvalues.
vector=V(:,index);[~,anchor]=max(abs(vector));
vector=vector*exp(-1j*angle(vector(anchor)));vector=vector/norm(vector);
info.eigenConcentration=largest/sum(positive);info.valid=true;
end

function [phase,info,phaseBandpass]=dmtrev3_boundary_phase_local(raw,t,valid,band,breaks,minRunSamples)
t=double(t(:));nt=size(raw,2);band=double(band(:).');
assert(numel(t)==nt&&nt>1&&all(isfinite(t))&&all(diff(t)>0));
assert(nargin>=6&&isnumeric(minRunSamples)&&isscalar(minRunSamples)&&isfinite(minRunSamples)&& ...
 minRunSamples>=3&&minRunSamples==round(minRunSamples), ...
 'Minimum phase run length must be an integer of at least three samples.');
if nargin<3||isempty(valid),valid=true(nt,1);end
valid=logical(valid(:));assert(numel(valid)==nt);
dt=diff(t);fs=1/median(dt);automatic=[true;dt>1.5/fs];
if nargin<5||isempty(breaks),breaks=automatic;
else,breaks=logical(breaks(:))|automatic;end
assert(numel(breaks)==nt);breaks(1)=true;
assert(numel(band)==2&&all(isfinite(band))&&band(1)>0&& ...
 band(1)<band(2)&&band(2)<fs/2,'Rev3:InvalidPhaseBand', ...
 'Phase band must satisfy 0 < lower < upper < slow-time Nyquist.');
continuous=valid(1:end-1)&valid(2:end)&~breaks(2:end);
assert(~any(abs(dt(continuous)*fs-1)>1e-3), ...
 'Phase filtering requires uniform samples within acquired continuous runs.');
[zerosFilter,polesFilter,filterGain]=butter(4,band/(fs/2),'bandpass');
[sos,sosGain]=zp2sos(zerosFilter,polesFilter,filterGain);
phase=nan(size(raw),'single');
common=all(isfinite(raw(:,valid)),2);
[first,last]=boundary_runs_local(valid,breaks);
shortRunCount=0;runLengths=[];
for run=1:numel(first)
 ix=first(run):last(run);n=numel(ix);if n<minRunSamples,shortRunCount=shortRunCount+1;continue;end
 runLengths(end+1)=n; %#ok<AGROW>
 gain=boundary_gain_local(n,sos,sosGain);
 for startRow=1:256:size(raw,1)
  rows=startRow:min(size(raw,1),startRow+255);rows=rows(common(rows));
  if isempty(rows),continue;end
  phase(rows,ix)=single(boundary_apply_local(double(raw(rows,ix)),t(ix),gain));
 end
end
for row=find(~common).'
 mask=valid&isfinite(double(raw(row,:)).');
 [first,last]=boundary_runs_local(mask,breaks);
 for run=1:numel(first)
  ix=first(run):last(run);n=numel(ix);if n<minRunSamples,shortRunCount=shortRunCount+1;continue;end
  gain=boundary_gain_local(n,sos,sosGain);
  phase(row,ix)=single(boundary_apply_local(double(raw(row,ix)),t(ix),gain));
 end
end
phaseBandpass=phase;
info=struct('order','actual_time_linear_detrend_then_even_reflection_spectral_bandpass_then_DC', ...
 'algorithmVersion','REV3_EVEN_SPECTRAL_BP_V1', ...
 'band_Hz',band,'lowerCutoff_Hz',band(1),'cutoff_Hz',band(2), ...
 'filterType','bandpass','filterOrder',4,'prototypeOrder',4, ...
 'digitalFilterOrder',8,'equivalentMagnitudeOrder',16, ...
 'filterSOS',sos,'filterSOSGain',sosGain,'FsSlow_Hz',fs, ...
 'zeroPhase',true,'zeroPhaseFilteringApplied',true, ...
 'boundaryPolicy','bounded_even_reflection_2N_spectral_Butterworth_squared_magnitude', ...
 'boundaryConditionIsMeasuredData',false,'sinusoidalExtrapolationApplied',false, ...
 'detrendDimension','slow_time','detrendPerContinuousSegment',true, ...
 'temporalDcRemovalApplied',true,'postFilterLinearDetrendApplied',false, ...
 'segmentOnInvalidOrTimeGap',true,'minimumRetainedRunSamples',minRunSamples, ...
 'minimumFilterSegmentFrames',minRunSamples,'shortRunCount',shortRunCount, ...
 'shortRunPolicy','retain_NaN_without_interpolation_or_time_axis_compression', ...
 'edgeExcludedFrames',0,'timeAxisCropped',false,'gapsFilled',false, ...
 'missingSampleInterpolation',false,'phaseRepairApplied',false, ...
 'spatialMedianSubtractionApplied',false,'firstSampleForcedZero',false, ...
 'phaseBandpassIncludesDetrend',true,'commonRunLengths',runLengths, ...
 'validSampleFraction',nnz(isfinite(phase))/numel(phase));
end

function gain=boundary_gain_local(n,sos,g)
% Evaluate the stable SOS transfer on the exact 2N even-reflection grid.
inverseZ=exp(-1i*pi*(0:2*n-1)/n);response=g*ones(1,2*n);
for section=1:size(sos,1)
 b=sos(section,1:3);a=sos(section,4:6);
 response=response.*(b(1)+b(2)*inverseZ+b(3)*inverseZ.^2)./ ...
  (a(1)+a(2)*inverseZ+a(3)*inverseZ.^2);
end
gain=min(1,max(0,abs(response).^2));gain(1)=0;
end

function y=boundary_apply_local(x,t,gain)
centeredTime=t(:).'-mean(t);x=bsxfun(@minus,x,mean(x,2));
x=x-(x*centeredTime.'/max(centeredTime*centeredTime.',realmin))*centeredTime;
reflected=[x fliplr(x)];
filtered=real(ifft(bsxfun(@times,fft(reflected,[],2),gain),[],2));
y=filtered(:,1:size(x,2));y=bsxfun(@minus,y,mean(y,2));
end

function [first,last]=boundary_runs_local(mask,breaks)
mask=logical(mask(:));
first=find(mask&[true;~mask(1:end-1)|breaks(2:end)]);
last=find(mask&[~mask(2:end)|breaks(2:end);true]);
end

function clock = cp_clock_markers_local(q,Nperiod,Nblock,Nsuffix,Nfft, ...
        Lcp,cpSyncLength,tx,p,qRate,cfg)
    q = q(:);
    if Nsuffix ~= 0 || Nperiod ~= Nblock
        error('CP synchronization geometry is inconsistent.');
    end

    % Stage 1: CP acquisition is payload independent.  Folding products from
    % different image blocks suppresses all non-CP correlations.
    cpModulo = ...
        estimate_cp_modulo_v4_local(q,Nperiod,Nfft,Lcp,cpSyncLength, ...
        cfg.syncFoldMaximumPeriods);

    firstPeriod = ceil((2-cpModulo)/Nperiod);
    lastPeriod = floor((numel(q)-Nblock-2-cpModulo)/Nperiod);
    periodNumber = (firstPeriod:lastPeriod).';
    predicted = cpModulo+periodNumber*Nperiod;
    if numel(predicted) < cfg.minimumFrames
        error('Only %d complete CP-DMT blocks fit in the record.',numel(predicted));
    end

    localSpan = max(8,round(cfg.syncRefineSpanSec*cfg.FsProcess_Hz));
    knownSearchSpan = max(localSpan,Lcp);
    safe = predicted-localSpan+Lcp-cpSyncLength >= 1 & ...
        predicted+localSpan+Lcp-1+Nfft <= numel(q);
    predicted = predicted(safe);
    periodNumber = periodNumber(safe);
    if numel(predicted) < cfg.minimumFrames
        error('Too few CP candidates remain after local-search edge guards.');
    end
    cpStarts = zeros(size(predicted));
    cpScores = zeros(size(predicted));
    for ii = 1:numel(predicted)
        [cpStarts(ii),cpScores(ii)] = refine_cp_start_v4_local( ...
            q,round(predicted(ii)),Nfft,Lcp,cpSyncLength,localSpan);
    end

    tagFrequency = tx.fBasebandBB_Hz(tx.tagPairBinsMatlab);
    tagBinsProcess = frequency_to_fft_bins_local( ...
        tagFrequency,cfg.FsProcess_Hz,Nfft);
    tagBinsProcess = reshape(tagBinsProcess,size(tx.tagPairBinsMatlab));
    codebook = double(tx.tagCodebook);
    idScoreMatrix = zeros(numel(cpStarts),tx.superframeBlocks,'single');
    for ii = 1:numel(cpStarts)
        start = round(cpStarts(ii));
        qUseful = double(q(start+Lcp:start+Lcp+Nfft-1));
        Q = fft(qUseful,Nfft)/sqrt(Nfft);
        pairProduct = Q(tagBinsProcess(2,:)).* ...
            conj(Q(tagBinsProcess(1,:)));
        pairProduct = pairProduct(:)./(abs(pairProduct(:))+eps);
        score = abs(codebook'*pairProduct)/size(codebook,1);
        idScoreMatrix(ii,:) = single(score(:).');
    end

    sequenceIndex = periodNumber-periodNumber(1);
    sequenceHypothesisScore = zeros(tx.superframeBlocks,1);
    scoreRows = (1:numel(sequenceIndex)).';
    for anchorCandidate = 0:tx.superframeBlocks-1
        candidateIds = mod(anchorCandidate+sequenceIndex, ...
            tx.superframeBlocks)+1;
        sequenceHypothesisScore(anchorCandidate+1) = mean(double( ...
            idScoreMatrix(sub2ind(size(idScoreMatrix), ...
            scoreRows,candidateIds))));
    end
    [orderedSequenceScore,orderedAnchor] = sort( ...
        sequenceHypothesisScore,'descend');
    sequenceAnchorMargin_dB = 20*log10( ...
        (orderedSequenceScore(1)+eps)/(orderedSequenceScore(2)+eps));
    anchorId = orderedAnchor(1)-1;
    expectedIds = mod(anchorId+sequenceIndex,tx.superframeBlocks);
    expectedIdScores = double(idScoreMatrix(sub2ind(size(idScoreMatrix), ...
        scoreRows,expectedIds+1)));
    if median(expectedIdScores) < cfg.syncMinimumBlockIdScore || ...
            sequenceAnchorMargin_dB < ...
            cfg.syncMinimumSequenceAnchorMargin_dB
        error('Rev4:ClockMarkers',['Block-ID acquisition is weak: expected-sequence median ', ...
            'score %.3f, anchor margin %.2f dB.'], ...
            median(expectedIdScores),sequenceAnchorMargin_dB);
    end
    blockIdsZeroBased = expectedIds;

    searchKeep = cpStarts-knownSearchSpan+Lcp >= 1 & ...
        cpStarts+knownSearchSpan+Lcp+min(Nfft, ...
        max(256,round(cfg.syncKnownDmtSamples)))-1 <= numel(q);
    cpStarts = cpStarts(searchKeep);
    cpScores = cpScores(searchKeep);
    sequenceIndex = sequenceIndex(searchKeep);
    blockIdsZeroBased = blockIdsZeroBased(searchKeep);
    if numel(cpStarts) < cfg.minimumFrames
        error('Too few blocks remain after full-CP known-waveform search guards.');
    end

    XtimingFrames = build_ideal_spectra_process_local( ...
        tx,blockIdsZeroBased,p,qRate,Nfft);
    matchedStarts = zeros(size(cpStarts));
    nKnown = min(Nfft,max(256,round(cfg.syncKnownDmtSamples)));
    for ii = 1:numel(cpStarts)
        useful = ifft(XtimingFrames(:,ii),Nfft)*sqrt(Nfft);
        matchedStarts(ii) = refine_known_dmt_start_v3_local( ...
            q,cpStarts(ii),Lcp,useful(1:nKnown),knownSearchSpan);
    end

    valid = true(size(matchedStarts));
    for iteration = 1:4
        coefficient = polyfit(double(sequenceIndex(valid)), ...
            double(matchedStarts(valid)),1);
        residual = double(matchedStarts)- ...
            polyval(coefficient,double(sequenceIndex));
        scale = 1.4826*median(abs(residual(valid)-median(residual(valid))))+eps;
        newValid = abs(residual) <= max(4,4*scale);
        if isequal(newValid,valid) || nnz(newValid) < cfg.minimumFrames, break; end
        valid = newValid;
    end
    % Reject bad markers only while fitting the clock, never DAS frames.
    matchedStarts = matchedStarts(valid);
    sequenceIndex = sequenceIndex(valid);
    coefficient = polyfit(double(sequenceIndex),double(matchedStarts),1);
    fittedPeriod = coefficient(1);
    fittedStarts = polyval(coefficient,double(sequenceIndex));
    matchedResidual = double(matchedStarts)-fittedStarts;
    sampleScale = fittedPeriod/Nperiod;

    assert(isfinite(sampleScale) && sampleScale>0 && median(cpScores)>=cfg.syncMinimumCpMetric, ...
        'Rev4:ClockUnavailable','Column-4 clock calibration failed.');
    % sequenceIndex zero corresponds to anchorId. Convert to TX block 0.
    clock = struct('epochSample',coefficient(2)-anchorId*fittedPeriod, ...
        'sampleScale',sampleScale,'sfo_ppm',(sampleScale-1)*1e6, ...
        'fitRmsSamples',sqrt(mean(matchedResidual.^2)), ...
        'markerCount',numel(sequenceIndex),'markerIndex',sequenceIndex, ...
        'markerResidualSamples',matchedResidual,'sourceColumn',4);
end

function value=cp_optional_delay_env_local(name,defaultValue)
text=strtrim(getenv(name));
if isempty(text),value=defaultValue;return;end
value=str2double(text);
assert(isscalar(value)&&isfinite(value),'DMT:ChannelDelayConfiguration', ...
    '%s must be empty or a finite sample delay.',name);
end

function branch=reconstruct_phase_local(Hframes,zChannel,zGauge,gaugeSamples,masks,t,validObs,tx,cfg,train,R)
% Preserve full-channel CP-FDE/PCC; recover phase only at requested centers.
% The physical channel includes right endpoints beyond the phase ROI.
[N,nt]=size(Hframes);M=numel(zChannel);
zGauge=double(zGauge(:));
assert(numel(zGauge)==M-gaugeSamples && numel(t)==nt);
assert(M<=N && isfield(tx,'fiberLength_m'));
range=double(cfg.phaseRange_m(:));
assert(numel(range)==2 && all(isfinite(range)) && range(1)<=range(2));
geometry=zGauge>=range(1) & zGauge<=range(2);
assert(any(geometry),'DMT:EmptyPhaseRange','No gauge centers lie in cfg.phaseRange_m.');
options=dmtpcc_options_local(train,R,geometry,cfg);
cachePath=[tempname(cfg.cacheDir) '_pcc_views.bin'];
cleaner=onCleanup(@()delete_fixed_view_cache_local(cachePath));
cache=dmtrev_build_view_cache_local(@(frames)double(Hframes(:,frames)),masks,M,nt,cachePath,'single');
reader=@(rows,frames)dmtrev_read_view_cache_local(cache,rows,frames);
branch=dmtrev_fuse_channel_views_local(reader,M,numel(masks),nt,gaugeSamples,t,validObs,options);
clear reader cache cleaner;
branch.zGauge_m=zGauge(branch.gaugeSourceIndices);
branch.phaseRange_m=range(:).';
[branch.phaseProcessed_rad,branch.phasePreprocessing]=dmtrev3_boundary_phase_local( ...
    branch.phaseRaw_rad,t,validObs,cfg.phaseBand_Hz,[], ...
    cfg.phaseFilterMinimumContinuousFrames);
branch.processedGaugeValidFraction=mean(isfinite(branch.phaseProcessed_rad),2);
branch.processedGaugePairFraction=mean(isfinite(branch.phaseProcessed_rad(:,1:end-1)) & ...
    isfinite(branch.phaseProcessed_rad(:,2:end)) & ...
    repmat((~branch.timeBreakMask(2:end)).',numel(branch.zGauge_m),1),2);
branch.processedSampleValidFraction=nnz(isfinite(branch.phaseProcessed_rad))/numel(branch.phaseProcessed_rad);
% Keep the original full physical channel and tail-energy diagnostics.
hAll=ifft(Hframes,N,1);h=hAll(1:M,:);
mainEnergy=sum(abs(h).^2,1);
if M<N,tailEnergy=sum(abs(hAll(M+1:end,:)).^2,1)+eps;else,tailEnergy=eps*ones(1,nt);end
branch.rangeMainToTail_dB=10*log10((mainEnergy+eps)./tailEnergy);
power=mean(abs(h).^2,2);
branch.meanChannelPower_dB=10*log10(power/(max(power)+eps)+eps);
if cfg.makeFigures || cfg.saveChannelMatrix,branch.hChannel=h;end
branch.zChannel_m=double(zChannel(:));
end

function out=dmtrev_fuse_channel_views_local(readViews,nDistance,nView,nFrame,gaugeBins,t,validObs,options)
% Fixed original PCC followed by a STATIC weakest-distance-bin screen.
% Then reject both endpoints of an over-limit adjacent wrapped phase increment.
validObs=logical(validObs(:));t=double(t(:));
geometryMask=logical(options.gaugeCenterMask(:));
assert(numel(geometryMask)==nDistance-gaugeBins && any(geometryMask));
assert(numel(validObs)==nFrame && numel(t)==nFrame && nFrame>1);
assert(all(isfinite(t)) && all(diff(t)>0) && any(validObs));
train=double(options.trainingIndices(:));
assert(~isempty(train) && all(train>=1 & train<=nFrame) && all(validObs(train)));
fraction=options.weakBinRejectFraction;
assert(isnumeric(fraction) && isreal(fraction) && isscalar(fraction) && ...
    isfinite(fraction) && fraction>=0 && fraction<1, ...
    'cfg.phaseWeakBinRejectFraction must lie in [0,1).');
rows=find(geometryMask);ng=numel(rows);
channelNeeded=false(nDistance,1);
channelNeeded(rows)=true;channelNeeded(rows+gaugeBins)=true;
channelIndices=find(channelNeeded);
% Keep original channel indices explicit; no channel-position renormalization.
channel=complex(nan(numel(channelIndices),nFrame));
channelLookup=zeros(nDistance,1);channelLookup(channelIndices)=1:numel(channelIndices);
coefficients=complex(zeros(nDistance,nView));effective=nan(nDistance,1);
trainingCount=zeros(nDistance,1);
fusionOptions=struct('trainingIndices',train,'noiseCovariance',options.noiseCovariance, ...
    'noiseRidgeRelative',options.noiseRidgeRelative);
runEdges=[1;find(diff(channelIndices)>1)+1;numel(channelIndices)+1];
for run=1:numel(runEdges)-1
    lo=channelIndices(runEdges(run));hi=channelIndices(runEdges(run+1)-1);
    for first=lo:options.batchRows:hi
        channelRows=first:min(hi,first+options.batchRows-1);
        H=double(readViews(channelRows,1:nFrame));
        [C,cal]=dmtrev_fixed_frequency_channel_segment_local(H,fusionOptions);
        channel(channelLookup(channelRows),:)=C;
        coefficients(channelRows,:)=cal.coefficients;
        effective(channelRows)=cal.effectiveViewCount;
        trainingCount(channelRows)=cal.trainingCompleteFrameCount;
    end
end
left=channelLookup(rows);right=channelLookup(rows+gaugeBins);
cl=channel(left,:);cr=channel(right,:);al=abs(cl);ar=abs(cr);
% A static, unnormalized fused-channel amplitude measure per gauge endpoint.
% Invalid complex values do not contribute to the across-frame medians.
scoreLeft=al(:,validObs);scoreRight=ar(:,validObs);
scoreLeft(~isfinite(cl(:,validObs)))=NaN;
scoreRight(~isfinite(cr(:,validObs)))=NaN;
endpointMedianAmplitude=[median(scoreLeft,2,'omitnan') median(scoreRight,2,'omitnan')];
score=min(endpointMedianAmplitude,[],2);
sortable=all(isfinite(endpointMedianAmplitude),2) & isfinite(score) & score>0;
candidate=find(sortable);nReject=round(fraction*numel(candidate));
weak=false(ng,1);
if nReject>0
    % The second key provides deterministic distance-bin tie breaking.
    [~,order]=sortrows([score(candidate) double(rows(candidate))],[1 2]);
    weak(candidate(order(1:nReject)))=true;
end
keepBin=sortable & ~weak;
numericFinite=isfinite(cl)&isfinite(cr)&isfinite(al)&isfinite(ar)&al>realmin&ar>realmin;
numericFinite=numericFinite & repmat(validObs.',ng,1);
keep=numericFinite & repmat(keepBin,1,nFrame);
unit=complex(nan(ng,nFrame));
    % Eq. (24) uses the farther endpoint times the conjugate of the nearer
    % one. Unit normalization preserves the phase of this gauge product.
unit(keep)=(cr(keep)./ar(keep)).*conj(cl(keep)./al(keep));
breaks=[true;diff(t)>1.5*median(diff(t))];
[unit,keep,transitionRejected,rejectedPairs,eligiblePairs]= ...
    dmtrev_wrapped_increment_gate_local(unit,keep,breaks,options.maximumWrappedIncrement_rad);
[phase,firstLoss]=dmtrev_unwrap_direct_gauge_local(unit,t,validObs,breaks);
pairs=keep(:,1:end-1)&keep(:,2:end)& ...
    repmat((validObs(1:end-1)&validObs(2:end)&~breaks(2:end)).',ng,1);
runCount=zeros(ng,1,'uint32');
for row=1:ng
    starts=keep(row,:)&[true (~keep(row,1:end-1)|breaks(2:end).')];
    runCount(row)=uint32(nnz(starts));
end
calibration=struct('coefficients',coefficients,'effectiveViewCount',effective, ...
    'trainingIndices',train,'trainingCompleteFrameCount',trainingCount, ...
    'computedChannelMask',channelNeeded,'noiseCovariance',options.noiseCovariance, ...
    'noiseRidgeRelative',options.noiseRidgeRelative, ...
    'weightConvention','C=sum(c.*H,view); sum(abs(c))=1; fixed across time');
quality=struct('mode','STATIC_WEAK_BIN_AND_TWO_SIDED_WRAPPED_INCREMENT_GATES', ...
    'scoreDefinition','min(median(abs(Cleft(validObs))),median(abs(Cright(validObs))))', ...
    'requestedRejectFraction',fraction,'sortableBinCount',nnz(sortable), ...
    'rejectedWeakBinCount',nnz(weak),'unavailableBinCount',nnz(~sortable), ...
    'retainedBinCount',nnz(keepBin),'actualRejectFractionOfSortableBins',nnz(weak)/max(nnz(sortable),1), ...
    'roundingRule','round(fraction*sortableBinCount)', ...
    'tieRule','ascending_original_distance_bin_index', ...
    'usesVibrationInformation',false,'wrappedIncrementGateApplied',true, ...
    'maximumWrappedIncrement_rad',options.maximumWrappedIncrement_rad, ...
    'wrappedIncrementComparison','absolute_increment_greater_than_or_equal_to_limit', ...
    'transitionRejectionPolicy','both_endpoints_of_each_original_eligible_pair_no_cascade', ...
    'eligibleAdjacentPairCount',nnz(eligiblePairs),'rejectedAdjacentPairCount',nnz(rejectedPairs), ...
    'transitionRejectedSampleCount',nnz(transitionRejected), ...
    'endpointMedianRatioGateApplied',false,'minimumCalibrationFrameGateApplied',false, ...
    'crossGapPhaseLinked',false,'minimumFilterRunIsSeparate',true, ...
    'numericFiniteSampleCount',nnz(numericFinite), ...
    'keptPhaseSampleCount',nnz(keep),'firstContinuityLossFrame',firstLoss,'runCount',runCount);
out=struct('phaseRaw_rad',single(phase),'phaseMap_rad',single(phase), ...
    'gaugeSourceIndices',rows,'geometryMask',true(ng,1), ...
    'weakBinScore',score,'endpointMedianAmplitude',endpointMedianAmplitude, ...
    'weakBinSortableMask',sortable,'weakBinRejectedMask',weak,'phaseBinKeepMask',keepBin, ...
    'numericPhaseValidMask',numericFinite,'gaugeReliableMask',keep,'validGaugePairMask',pairs, ...
    'transitionRejected',transitionRejected,'wrappedIncrementRejectedPairMask',rejectedPairs, ...
    'validGauge',keepBin & any(keep,2),'validObservationMask',validObs, ...
    'timeBreakMask',breaks,'nViews',nView, ...
    'pccGaugeEffectiveViews',min(effective(rows),effective(rows+gaugeBins)), ...
    'calibration',calibration,'phaseReliability',quality, ...
    'fusedChannel',single(channel),'fusedChannelSourceIndices',channelIndices);
end

function [unit,keep,rejected,rejectedPairs,eligiblePairs]=dmtrev_wrapped_increment_gate_local(unit,keep,breaks,limit)
% Compare ORIGINAL eligible neighbours once; no cascading rejection.
% Every over-limit connection rejects BOTH endpoints. Zero steps are valid.
% Never compare across a missing/invalid observation or an acquisition gap.
assert(isequal(size(unit),size(keep))&&size(unit,2)==numel(breaks));
validateattributes(limit,{'numeric'},{'real','finite','scalar','>',0,'<=',pi});
keep=logical(keep);breaks=logical(breaks(:));breaks(1)=true;
eligiblePairs=keep(:,1:end-1)&keep(:,2:end)& ...
    repmat((~breaks(2:end)).',size(keep,1),1);
step=abs(angle(unit(:,2:end).*conj(unit(:,1:end-1))));
rejectedPairs=eligiblePairs & step>=limit;
rejected=false(size(keep));
rejected(:,1:end-1)=rejectedPairs;
rejected(:,2:end)=rejected(:,2:end)|rejectedPairs;
keep=keep & ~rejected;
unit(~keep)=complex(NaN,NaN);
end

function options=dmtpcc_options_local(train,noiseCovariance,geometryMask,cfg)
options=struct('trainingIndices',train,'noiseCovariance',noiseCovariance, ...
    'noiseRidgeRelative',cfg.frequencyNoiseRidgeRelative, ...
    'batchRows',cfg.frequencyFusionBatchRows,'gaugeCenterMask',logical(geometryMask(:)), ...
    'weakBinRejectFraction',cfg.phaseWeakBinRejectFraction, ...
    'maximumWrappedIncrement_rad',cfg.phaseMaximumWrappedIncrement_rad);
assert(isnumeric(options.batchRows) && isscalar(options.batchRows) && ...
    isfinite(options.batchRows) && options.batchRows>=1 && options.batchRows==round(options.batchRows));
end

function [branches,evaluation]=evaluate_phase_local(branches,z,t,cfg)
    % Select the highest-RMS finite window within the configured search range.
    z=double(z(:));t=double(t(:).');nz=numel(z);nt=numel(t);
    assert(nz>=2&&nt>=2,'Nonempty distance and time grids are required.');
    assert(all(isfinite(z))&&all(diff(z)>0)&&all(isfinite(t))&&all(diff(t)>0));
    dz=median(diff(z));dt=median(diff(t));
    assert(max(abs(diff(z)-dz))<=max(1e-8,1e-6*dz),'A uniform common distance grid is required.');
    validateattributes(cfg.vibrationRegionWidth_m,{'numeric'},{'real','finite','scalar','positive'});
    validateattributes(cfg.vibrationRegionSearchRange_m,{'numeric'},{'real','finite','vector','numel',2});
    searchRange=double(cfg.vibrationRegionSearchRange_m(:).');
    assert(searchRange(2)>searchRange(1),'ROI search range must be increasing.');
    nroi=max(1,round(cfg.vibrationRegionWidth_m/dz));
    assert(nroi<=nz,'Requested vibration ROI is wider than the retained distance grid.');
    p=branches.phaseProcessed_rad;
    assert(isnumeric(p)&&isreal(p)&&isequal(size(p),[nz nt]),'Processed phase must have size distance x frame.');
    activity=das_row_absmean_local(p);
    timeBreak=false(1,nt);timeBreak(1)=true;
    timeBreak(2:end)=abs(diff(t)-dt)>max(1e-9,0.01*dt);
    evaluation=struct('phaseSource','phaseProcessed_rad','roiSelection', ...
        'independent_maximum_finite_bin_frame_RMS_window_in_search_range', ...
        'phaseModified',false,'distance_m',z,'slowTime_s',t, ...
        'distancePitch_m',dz,'roiRequestedWidth_m',cfg.vibrationRegionWidth_m, ...
        'roiSearchRange_m',searchRange,'roiRequestedBinCount',nroi, ...
        'roiActualCellWidth_m',nroi*dz,'activity_rad',activity, ...
        'roiRmsDefinition','sqrt(sum(finite phase.^2)/number of finite bin-frame samples)', ...
        'vbrDefinition','20*log10(mean(abs(signal finite bin-frame pairs))/mean(abs(background finite bin-frame pairs)))', ...
        'vbrIsPowerSnr',false,'method',struct([]));
    m=das_select_roi_local(p,z,nroi,dz,searchRange);
    m.name=branches.name;ids=m.roiBinIndices;
    m.signal=das_region_metric_local(p,m.signalMask);
    m.background=das_region_metric_local(p,m.backgroundMask);
    [m.vbrLinear,m.vbr_dB,m.vbrStatus]=das_ratio_local(m.signal.meanAbs_rad,m.background.meanAbs_rad);
    m.breakBefore=das_breaks_local(branches,cfg,timeBreak,nt);
    m.trace=das_trace_local(p,activity,ids,z,t,m.breakBefore,cfg);
    if ~m.roiAvailable,m.trace.status=m.roiStatus;end
    m.trace.maximumAbsoluteWrappedIncrement_rad=NaN;
    if m.trace.available
        raw=double(branches.phaseRaw_rad(m.trace.binIndex,:));
        m.trace.maximumAbsoluteWrappedIncrement_rad=max(abs(angle(exp(1j*diff(raw)))));
    end
    evaluation.method=m;
    branches.comparison=m;
    if m.roiAvailable
        fprintf('%s: ROI bins %d:%d, centers %.3f..%.3f m, cell width %.3f m; RMS %.6g rad; VBR %.4f dB.\n', ...
            m.name,ids(1),ids(end),m.roiCenterRange_m,m.roiCellWidth_m,m.roiWindowRms_rad,m.vbr_dB);
    else
        fprintf('%s: no eligible vibration ROI inside %.3f..%.3f m (%s).\n',m.name,searchRange,m.roiStatus);
    end
    fprintf('  Mean |phase| signal/background %.6g / %.6g rad; finite exposure %.3f%% / %.3f%%; trace %s.\n', ...
        m.signal.meanAbs_rad,m.background.meanAbs_rad,100*m.signal.coverageFraction,100*m.background.coverageFraction,m.trace.status);
    if m.trace.available
        fprintf('  Trace selection %s; spatial support %g/%d complete ROI bins.\n',m.trace.selection,m.trace.spatialConsistency.groupBinCount,m.trace.completeCandidateCount);
        fprintf('  Trace bin %d at %.3f m; fitted f %.6f Hz, amplitude %.6g rad, correlation %.6f, R^2 %.6f.\n', ...
            m.trace.binIndex,m.trace.distance_m,m.trace.fit.frequency_Hz,m.trace.fit.amplitude_rad,m.trace.fit.correlation,m.trace.fit.rSquared);
        fprintf('  Selected raw trace maximum abs(wrapped increment): %.6f pi (diagnostic only; pre-unwrap gate already applied).\n', ...
            m.trace.maximumAbsoluteWrappedIncrement_rad/pi);
    end
end

function r=das_select_roi_local(p,z,nroi,dz,searchRange)
    % Maximize RMS over finite distance-by-frame samples.
% Whole bin cells must lie inside the search interval; NaNs are excluded,
% never filled. Retain the previous at-least-half-usable-spatial-bins rule.
nz=numel(z);nt=size(p,2);kernel=ones(nroi,1);
first=(1:nz-nroi+1).';last=first+nroi-1;
tol=max(1e-8,1e-6*dz);
inside=z(first)-dz/2>=searchRange(1)-tol & ...
    z(last)+dz/2<=searchRange(2)+tol;
assert(any(inside),'No complete requested-width ROI fits inside the search range.');
valid=isfinite(p);x=double(p);x(~valid)=0;
perBinCount=sum(valid,2);perBinEnergy=sum(x.^2,2);
count=conv(perBinCount,kernel,'valid');
validBins=conv(double(perBinCount>0),kernel,'valid');
score=sqrt(conv(perBinEnergy,kernel,'valid')./max(count,1));
score(~inside | count==0 | validBins<ceil(nroi/2))=NaN;
r=struct('roiAvailable',false,'roiStatus','no_eligible_finite_window_in_search_range', ...
    'roiBinIndices',zeros(0,1),'roiBinCount',0,'roiCenterRange_m',[NaN NaN], ...
    'roiCellRange_m',[NaN NaN],'roiCellWidth_m',NaN,'roiCenterSpan_m',NaN, ...
    'roiWindowRms_rad',NaN,'roiValidBinCount',0,'roiMinimumValidBins',ceil(nroi/2), ...
    'roiValidBinFrameCount',0,'roiCoverageFraction',NaN, ...
    'signalMask',false(nz,1),'backgroundMask',true(nz,1));
eligible=find(isfinite(score));
if isempty(eligible),return;end
% MATLAB max selects the first (lowest-distance) window on exact ties.
[~,best]=max(score(eligible));i=eligible(best);ids=(i:i+nroi-1).';
r.roiAvailable=true;r.roiStatus='maximum_finite_sample_window_RMS';
r.roiBinIndices=ids;r.roiBinCount=nroi;r.roiCenterRange_m=[z(ids(1)) z(ids(end))];
r.roiCellRange_m=[z(ids(1))-dz/2 z(ids(end))+dz/2];
r.roiCellWidth_m=nroi*dz;r.roiCenterSpan_m=z(ids(end))-z(ids(1));
r.roiWindowRms_rad=score(i);r.roiValidBinCount=validBins(i);
r.roiValidBinFrameCount=count(i);r.roiCoverageFraction=count(i)/(nroi*nt);
r.signalMask(ids)=true;r.backgroundMask=~r.signalMask;
end

function a=das_row_absmean_local(p)
valid=isfinite(p);x=double(p);x(~valid)=0;n=sum(valid,2);
a=sum(abs(x),2)./max(n,1);a(n==0)=NaN;
end

function m=das_region_metric_local(p,mask)
x=double(p(mask,:));valid=isfinite(x);n=nnz(valid);possible=numel(x);
x(~valid)=0;
m=struct('binCount',nnz(mask),'validBinFrameCount',n,'possibleBinFrameCount',possible, ...
    'coverageFraction',NaN,'meanAbs_rad',NaN,'absoluteSum_rad',sum(abs(x(:))));
if possible>0,m.coverageFraction=n/possible;end
if n>0,m.meanAbs_rad=m.absoluteSum_rad/n;end
end

function [linear,db,status]=das_ratio_local(a,b)
linear=NaN;db=NaN;status='missing_or_undefined';
if ~(isfinite(a)&&isfinite(b)&&a>=0&&b>=0),return;end
if b>0
    linear=a/b;
    if a>0,db=20*(log10(a)-log10(b));status='finite_positive_background';
    else,db=-Inf;status='zero_signal_positive_background';end
elseif a>0
    linear=Inf;db=Inf;status='positive_signal_zero_background';
else
    status='zero_signal_and_background_undefined';
end
end

function breaks=das_breaks_local(branch,cfg,inferred,nt)
breaks=logical(inferred(:).');
for label={'phaseBreakBefore','breakBefore','breaks'}
    key=label{1};
    if isfield(branch,key)&&~isempty(branch.(key))
        value=logical(branch.(key));
        assert(isvector(value)&&numel(value)==nt,'Branch time-break metadata must contain one value per frame.');
        breaks=breaks|value(:).';
    end
    if isfield(cfg,key)&&~isempty(cfg.(key))
        value=logical(cfg.(key));
        assert(isvector(value)&&numel(value)==nt,'Configured time-break metadata must contain one value per frame.');
        breaks=breaks|value(:).';
    end
end
breaks(1)=true;
end

function trace=das_trace_local(p,activity,roi,z,t,breaks,cfg)
nt=numel(t);
trace=struct('available',false,'status','no_full_record_finite_ROI_bin', ...
    'selection','strongest_full_record_finite_single_bin_in_branch_ROI', ...
    'binIndex',NaN,'distance_m',NaN,'completeCandidateCount',0, ...
    'phase_rad',nan(1,nt),'subtractedMean_rad',NaN,'breakBefore',breaks, ...
    'frequency_Hz',[],'psd_rad2_per_Hz',[],'sinePsd_rad2_per_Hz',[], ...
    'psdInfo',struct(),'spatialConsistency',struct('used',false,'groupBinCount',NaN), ...
    'fit',das_empty_fit_local(nt));
if isempty(roi),trace.status='no_eligible_ROI';return;end
if any(breaks(2:end)),trace.status='no_trace_record_has_time_break';return;end
complete=all(isfinite(p(roi,:)),2);candidates=roi(complete);
trace.completeCandidateCount=numel(candidates);
if isempty(candidates),return;end
[candidates,trace.spatialConsistency]=das_consistent_trace_candidates_local(p,candidates,activity,cfg);
if isempty(candidates)
    trace.status='no_spatially_consistent_complete_ROI_group';return;
end
if trace.spatialConsistency.used
    trace.selection='strongest_complete_single_bin_in_dominant_same_branch_waveform_consensus';
end
v=activity(candidates);peak=max(v);tol=8*eps(max(1,abs(peak)));
candidates=candidates(abs(v-peak)<=tol);
centre=(z(roi(1))+z(roi(end)))/2;offset=abs(z(candidates)-centre);
tol=8*eps(max(1,max(abs(z(roi)))));
candidates=candidates(offset<=min(offset)+tol);index=candidates(1);
trace.binIndex=index;trace.distance_m=z(index);trace.available=true;trace.status='full_record_single_bin_available';
y=double(p(index,:));trace.subtractedMean_rad=mean(y);y=y-trace.subtractedMean_rad;trace.phase_rad=y;
if nt<16,trace.status='trace_available_but_fewer_than_16_frames_for_PSD_fit';return;end
fs=1/median(diff(t));nfft=max(cfg.tracePsdNfft,2^nextpow2(nt));
assert(isscalar(nfft)&&isfinite(nfft)&&nfft==round(nfft)&&mod(nfft,2)==0);
band=double(cfg.phaseBand_Hz(:).');
assert(numel(band)==2&&all(isfinite(band))&&band(1)>=0&&band(2)>band(1)&&band(2)<fs/2);
[P,f,info]=das_psd_local(y,fs,nfft,band(2));
trace.frequency_Hz=f;trace.psd_rad2_per_Hz=P;trace.psdInfo=info;
use=find(f>=band(1)&f<=band(2)&f>0&isfinite(P)&P>0);
if isempty(use),trace.status='trace_available_without_positive_inband_PSD';return;end
[~,i]=max(P(use));seed=f(use(i));resolution=fs/nt;
halfWidth=max(resolution,fs/nfft);
trace.fit=das_sine_fit_local(y,t,seed,halfWidth,band,resolution);
if trace.fit.available
    [trace.sinePsd_rad2_per_Hz,ff]=das_psd_local(trace.fit.model_rad,fs,nfft,band(2));
    assert(isequal(ff,f),'Observed and sine PSD frequency grids differ.');
    trace.status='full_record_trace_and_sine_fit_available';
else
    trace.sinePsd_rad2_per_Hz=nan(size(P));trace.status='full_record_trace_available_sine_fit_failed';
end
end

function [selected,info]=das_consistent_trace_candidates_local(p,candidates,activity,cfg)
% Select an observed SINGLE bin; never average, replace or repair its phase.
% Each potential anchor is supported by correlated PEERS, excluding itself.
% Peer activity ranks support groups; a large isolated excursion has no vote.
selected=candidates;
info=struct('used',false,'mode',cfg.traceSelectionMode,'completeCandidateCount',numel(candidates), ...
    'correlationThreshold',cfg.traceMinimumSpatialCorrelation,'minimumBins',cfg.traceMinimumConsistentBins, ...
    'groupBinCount',numel(candidates),'groupBinIndices',candidates,'anchorBinIndex',NaN, ...
    'peerActivitySupport',NaN,'usesOtherBranch',false,'usesToneFit',false);
if strcmpi(cfg.traceSelectionMode,'STRONGEST_COMPLETE'),return;end
assert(strcmpi(cfg.traceSelectionMode,'SPATIAL_CONSENSUS_THEN_STRONGEST'),'Unknown traceSelectionMode.');
validateattributes(cfg.traceMinimumSpatialCorrelation,{'numeric'},{'real','scalar','finite','>',0,'<=',1});
validateattributes(cfg.traceMinimumConsistentBins,{'numeric'},{'real','scalar','integer','>=',2});
info.used=true;selected=[];info.groupBinCount=0;info.groupBinIndices=[];
v=double(p(candidates,:));v=v-mean(v,2);norms=sqrt(sum(v.^2,2));
usable=isfinite(norms)&norms>0&isfinite(activity(candidates))&activity(candidates)>0;
candidates=candidates(usable);v=v(usable,:)./norms(usable);
if numel(candidates)<cfg.traceMinimumConsistentBins,return;end
correlation=min(1,abs(v*v.'));peers=correlation>=cfg.traceMinimumSpatialCorrelation;
peers(1:numel(candidates)+1:end)=false;
support=peers*double(activity(candidates));
support(sum(peers,2)+1<cfg.traceMinimumConsistentBins)=-Inf;
[best,anchor]=max(support);if ~isfinite(best),return;end
group=correlation(anchor,:)>=cfg.traceMinimumSpatialCorrelation;
selected=candidates(group);
info.groupBinCount=numel(selected);info.groupBinIndices=selected;
info.anchorBinIndex=candidates(anchor);info.peerActivitySupport=best;
end

function fit=das_empty_fit_local(nt)
fit=struct('available',false,'frequency_Hz',NaN,'seedFrequency_Hz',NaN, ...
    'amplitude_rad',NaN,'phase_rad',NaN,'meanCorrection_rad',NaN,'coefficients',[NaN;NaN], ...
    'model_rad',nan(1,nt),'residual_rad',nan(1,nt),'rmse_rad',NaN, ...
    'correlation',NaN,'rSquared',NaN,'nominalResolution_Hz',NaN, ...
    'model','finite_sample_zero_mean_single_frequency_sine','status','not_fitted');
end

function fit=das_sine_fit_local(y,t,seed,halfWidth,band,resolution)
fit=das_empty_fit_local(numel(y));fit.seedFrequency_Hz=seed;fit.nominalResolution_Hz=resolution;
y=double(y(:));u=double(t(:))-t(1);
if ~any(abs(y)>0),fit.status='zero_signal';return;end
lo=max([band(1),seed-halfWidth,resolution]);hi=min(band(2),seed+halfWidth);
if lo>hi,fit.status='frequency_unresolved_in_record';return;end
candidate=unique([lo;hi;min(max(seed,lo),hi);linspace(lo,hi,33).']);
sse=arrayfun(@(frequency)das_sine_profile_local(frequency,u,y),candidate);
[best,ii]=min(sse);frequency=candidate(ii);
if ~isfinite(best),fit.status='ill_conditioned_sine_basis';return;end
left=candidate(max(1,ii-1));right=candidate(min(numel(candidate),ii+1));
if right>left
    opt=optimset('Display','off','TolX',1e-7);
    [refined,value]=fminbnd(@(nu)das_sine_profile_local(nu,u,y),left,right,opt);
    if isfinite(value)&&value<best,frequency=refined;end
end
[~,coeff,means,model]=das_sine_profile_local(frequency,u,y);
error=y-model;fit.available=all(isfinite(model));fit.status='fitted';
fit.frequency_Hz=frequency;fit.coefficients=coeff;fit.amplitude_rad=hypot(coeff(1),coeff(2));
fit.phase_rad=atan2(coeff(2),coeff(1));fit.meanCorrection_rad=-means*coeff;
fit.model_rad=model.';fit.residual_rad=error.';fit.rmse_rad=sqrt(mean(error.^2));
a=y-mean(y);b=model-mean(model);den=sqrt(sum(a.^2)*sum(b.^2));
if den>0,fit.correlation=sum(a.*b)/den;end
den=sum(a.^2);if den>0,fit.rSquared=1-sum(error.^2)/den;end
end

function [sse,coeff,means,model]=das_sine_profile_local(frequency,u,y)
raw=[sin(2*pi*frequency*u) cos(2*pi*frequency*u)];means=mean(raw,1);X=raw-means;
coeff=nan(2,1);model=nan(size(y));sse=Inf;
if rcond(X.'*X)<1e-12,return;end
coeff=X\y;model=X*coeff;sse=sum((y-model).^2);
end

function [P,f,info]=das_psd_local(y,fs,nfft,upper)
% Same one-sided Hann density estimator for actual trace and fitted sine.
% The weighted DC subtraction is a PSD-only operation.
y=double(y(:).');n=numel(y);assert(n>=16&&all(isfinite(y))&&nfft>=n);
w=hann(n,'periodic').';mu=sum(y.*w)/sum(w);x=(y-mu).*w;
X=fft(x,nfft);P=abs(X(1:nfft/2+1)).^2/(fs*sum(w.^2));P(2:end-1)=2*P(2:end-1);
allf=(0:nfft/2)*fs/nfft;
keep=allf<upper;hi=find(allf>=upper,1);assert(~isempty(hi)&&hi>1);
alpha=(upper-allf(hi-1))/(allf(hi)-allf(hi-1));last=(1-alpha)*P(hi-1)+alpha*P(hi);
P=[P(keep) last];f=[allf(keep) upper];
info=struct('estimator','one_sided_periodic_Hann_density_after_weighted_DC_removal', ...
    'units','rad^2/Hz','sampleRate_Hz',fs,'nfft',nfft,'sampleCount',n, ...
    'weightedMeanRemoved_rad',mu,'nominalResolution_Hz',fs/n,'windowEnergy',sum(w.^2));
end

function figures=plot_das_local(branches,z,t,evaluation,cfg)
    visibility='off';if cfg.showFigures,visibility='on';end
    z=double(z(:));tms=1000*(double(t(:).')-t(1));
    m=evaluation.method; roi=m.roiCenterRange_m/1000;
    name=branches.name; p=branches.phaseProcessed_rad;
    figures=gobjects(1,3);
    figures(1)=figure(1);clf(figures(1));set(figures(1),'Name','TX reference: differential phase','Color','w','Visible',visibility,'Position',[60 50 1450 560]);
    ax=axes('Parent',figures(1)); plot(ax,z/1000,p,'LineWidth',0.35);
    grid(ax,'on');xlim(ax,cfg.phaseRange_m/1000);ylim(ax,[-5 5]);ylabel(ax,'Differential phase (rad)');xlabel(ax,'Distance (km)');
    if m.roiAvailable
        xline(ax,roi(1),'k:','HandleVisibility','off');xline(ax,roi(2),'k:','HandleVisibility','off');
    end
    title(ax,sprintf('%s | ROI %.3f..%.3f m | RMS %.4g rad | VBR %.3f dB', ...
        name,m.roiCenterRange_m,m.roiWindowRms_rad,m.vbr_dB),'Interpreter','none');
    figures(2)=figure(2);clf(figures(2));set(figures(2),'Name','TX reference: differential phase maps','Color','w','Visible',visibility,'Position',[80 60 1550 560]);
    tl=tiledlayout(figures(2),1,2,'TileSpacing','compact','Padding','compact');
    for col=1:2
        ax=nexttile(tl,col);
        if col==1,rows=true(size(z));limits=cfg.phaseRange_m/1000;label='full retained range';
        else,limits=cfg.phaseZoomRange_m/1000;rows=z>=cfg.phaseZoomRange_m(1)&z<=cfg.phaseZoomRange_m(2);label='vibration-region view';end
        if any(rows)
            h=imagesc(ax,tms,z(rows)/1000,p(rows,:));set(h,'AlphaData',double(isfinite(p(rows,:))));
            set(ax,'YDir','normal','Color',[0.92 0.92 0.92]);
        end
        ylim(ax,limits);xlim(ax,[tms(1) tms(end)]);clim(ax,cfg.phaseMapColorLimits_rad);colormap(ax,turbo(256));
        cb=colorbar(ax);cb.Label.String='Differential phase (rad)';
        if m.roiAvailable
            yline(ax,roi(1),'k:','HandleVisibility','off');yline(ax,roi(2),'k:','HandleVisibility','off');
        end
        xlabel(ax,'Slow time (ms)');ylabel(ax,'Distance (km)');title(ax,sprintf('%s | %s',name,label),'Interpreter','none');
    end
    figures(3)=figure(3);clf(figures(3));set(figures(3),'Name','Vibration trace and spectrum','Color','w','Visible',visibility,'Position',[100 70 1050 820]);
    tl=tiledlayout(figures(3),2,1,'TileSpacing','compact','Padding','compact');
    trace=m.trace; ax=nexttile(tl,1);
    if trace.available
        plot(ax,tms,trace.phase_rad,'b-','LineWidth',1);hold(ax,'on');
        if trace.fit.available
            plot(ax,tms,trace.fit.model_rad,'r--','LineWidth',1.1);
            legend(ax,{'Measured differential phase','DC-free sine model'},'Location','best');
        end
        title(ax,sprintf('%s | bin %d, %.3f m\nf = %.3f Hz, correlation = %.4f', ...
            name,trace.binIndex,trace.distance_m,trace.fit.frequency_Hz,trace.fit.correlation),'Interpreter','none');
        xlim(ax,[tms(1) tms(end)]);grid(ax,'on');
    else
        das_no_trace_local(ax,name,trace.status);
    end
    xlabel(ax,'Slow time (ms)');ylabel(ax,'Differential phase (rad)');
    ax=nexttile(tl,2);
    if trace.available&&~isempty(trace.frequency_Hz)
        plot(ax,trace.frequency_Hz,10*log10(trace.psd_rad2_per_Hz),'b-','LineWidth',1);hold(ax,'on');
        if trace.fit.available
            plot(ax,trace.frequency_Hz,10*log10(trace.sinePsd_rad2_per_Hz),'r--','LineWidth',1.1);
            legend(ax,{'Measured trace PSD','DC-free sine-model PSD'},'Location','best');
        end
        xlim(ax,[0 cfg.phaseBand_Hz(2)]);grid(ax,'on');
        values=trace.psd_rad2_per_Hz(trace.frequency_Hz>0);
        values=values(isfinite(values)&values>0);
        if ~isempty(values),psdPeak=max(10*log10(values));ylim(ax,[psdPeak-100 psdPeak+5]);end
        title(ax,sprintf('%s | Hann-windowed PSD',name),'Interpreter','none');
    else
        das_no_trace_local(ax,name,trace.status);
    end
    xlabel(ax,'Frequency (Hz)');ylabel(ax,'PSD (dB rad^2/Hz)');
end

function das_no_trace_local(ax,name,status)
title(ax,name,'Interpreter','none');text(ax,0.5,0.5,{'No complete-record trace',strrep(status,'_',' ')}, ...
    'Units','normalized','HorizontalAlignment','center','Interpreter','none');grid(ax,'on');
end

function summary=write_das_outputs_local(branches,evaluation,z,t,cfg,pathStem)
    m=evaluation.method;tr=m.trace;g=branches.phaseReliability;
    row=struct('Reference',string(branches.name),'Frames',numel(t), ...
        'PhaseFirstCenter_m',z(1),'PhaseLastCenter_m',z(end),'DistanceBins',numel(z), ...
        'RejectedWeakBins',g.rejectedWeakBinCount,'SortableBins',g.sortableBinCount, ...
        'ActualRejectedFraction',g.actualRejectFractionOfSortableBins, ...
        'UnavailableBins',g.unavailableBinCount, ...
        'PhaseIncrementLimit_pi',g.maximumWrappedIncrement_rad/pi, ...
        'RejectedPhaseConnections',g.rejectedAdjacentPairCount, ...
        'RejectedPhaseEndpointSamples',g.transitionRejectedSampleCount,'ROIFirstCenter_m',m.roiCenterRange_m(1), ...
        'ROILastCenter_m',m.roiCenterRange_m(2),'ROIBins',m.roiBinCount, ...
        'ROICellWidth_m',m.roiCellWidth_m,'ROIAvailable',m.roiAvailable, ...
        'ROIStatus',string(m.roiStatus),'ROIWindowRms_rad',m.roiWindowRms_rad, ...
        'ROISearchStart_m',evaluation.roiSearchRange_m(1),'ROISearchEnd_m',evaluation.roiSearchRange_m(2), ...
        'SignalMeanAbsPhase_rad',m.signal.meanAbs_rad, ...
        'BackgroundMeanAbsPhase_rad',m.background.meanAbs_rad,'VBR_linear',m.vbrLinear, ...
        'VBR_dB',m.vbr_dB,'SignalCoverage',m.signal.coverageFraction, ...
        'BackgroundCoverage',m.background.coverageFraction,'TraceStatus',string(tr.status), ...
        'TraceDistance_m',tr.distance_m, ...
        'TraceSpatialConsensusBins',tr.spatialConsistency.groupBinCount,'TraceBin',tr.binIndex, ...
        'FitFrequency_Hz',tr.fit.frequency_Hz,'FitAmplitude_rad',tr.fit.amplitude_rad, ...
        'FitCorrelation',tr.fit.correlation,'FitR2',tr.fit.rSquared, ...
        'MaximumWrappedIncrement_pi',tr.maximumAbsoluteWrappedIncrement_rad/pi, ...
        'MatReferenceDelaySamples',0,'MatReferenceDelayEquivalent_m',0, ...
        'InputCsv',string(cfg.inputCsv));
    raw=nan(numel(t),1);processed=raw;model=raw;
    if tr.available
        raw=double(branches.phaseRaw_rad(tr.binIndex,:)).';
        processed=double(branches.phaseProcessed_rad(tr.binIndex,:)).';
        model=double(tr.fit.model_rad(:));
    end
    T=table(double(t(:)),raw,processed,model,isfinite(processed), ...
        double(cfg.timestamp.txBlockNumber(:)),double(cfg.timestamp.txBlockIdZeroBased(:)), ...
        'VariableNames',{'Time_s','RawGaugePhase_rad','ProcessedGaugePhase_rad', ...
        'SineModel_rad','ReliableObservation','TxBlockNumber','TxBlockID_ZeroBased'});
    writetable(T,fullfile(cfg.outputDir,[pathStem '_MAT_selected_trace.csv']));
    summary=struct2table(row);writetable(summary,cfg.outputCsv);
end

function [x,meta] = read_or_build_awg_timing_cache_local( ...
        inputCsv,cacheFile,metaFile,cfg)
    source = dir(inputCsv);
    if isempty(source)
        error('Cannot find four-column DSO CSV: %s',inputCsv);
    end
    if exist(cacheFile,'file') == 2 && exist(metaFile,'file') == 2
        old = load(metaFile,'meta');
        info = dir(cacheFile);
        if isfield(old,'meta') && ...
                isfield(old.meta,'cacheVersion') && ...
                old.meta.cacheVersion == cfg.awgTimingCacheVersion && ...
                strcmp(old.meta.sourceFile,inputCsv) && ...
                old.meta.sourceBytes == source.bytes && ...
                old.meta.sourceDatenum == source.datenum && ...
                old.meta.sourceColumn == 4 && ...
                old.meta.FsIn_Hz == cfg.FsAdc_Hz && ...
                old.meta.FsOut_Hz == cfg.FsCache_Hz && ...
                old.meta.lowpassOrder == cfg.awgTimingLowpassOrder && ...
                old.meta.lowpassCutoff_Hz == ...
                cfg.awgTimingLowpassCutoff_Hz && ...
                old.meta.lowpassKaiserBeta == ...
                cfg.awgTimingLowpassKaiserBeta && ...
                old.meta.dcBlockPole == cfg.awgTimingDcBlockPole && ...
                info.bytes == 4*old.meta.nSamples
            meta = old.meta;
            fprintf('Reusing column-4 timing cache: %s\n',cacheFile);
            [x,meta]=read_timing_samples_local(cacheFile,meta,cfg);
            return;
        end
    end
    fprintf('Streaming CSV column 4 for clock alignment only...\n');
    b = fir1(cfg.awgTimingLowpassOrder, ...
        cfg.awgTimingLowpassCutoff_Hz/(cfg.FsAdc_Hz/2), ...
        kaiser(cfg.awgTimingLowpassOrder+1, ...
        cfg.awgTimingLowpassKaiserBeta));
    b = single(b(:));
    lowState = zeros(numel(b)-1,1,'single');
    dcState = zeros(1,1,'single');
    fidIn = fopen(inputCsv,'rb');
    if fidIn < 0, error('Cannot open %s',inputCsv); end
    fidOut = fopen(cacheFile,'w','ieee-le');
    if fidOut < 0
        fclose(fidIn);
        error('Cannot create %s',cacheFile);
    end
    cleanupIn = onCleanup(@() fclose_if_open_local(fidIn));
    cleanupOut = onCleanup(@() fclose_if_open_local(fidOut));
    cp_seek_four_column_data_local(fidIn,4);
    rawOffset = 0;
    nSamples = 0;
    rawSum = 0;
    rawPower = 0;
    while true
        raw = single(read_csv_column_local(fidIn,'%*s%*s%*s%f',cfg.csvBlockRows));
        if isempty(raw), break; end
        rawSum = rawSum+sum(double(raw));
        rawPower = rawPower+sum(double(raw).^2);
        [raw,dcState] = filter(single([1 -1]), ...
            single([1 -cfg.awgTimingDcBlockPole]),raw,dcState);
        [low,lowState] = filter(b,1,raw,lowState);
        firstPick = 1+mod(-rawOffset,cfg.ddcDecimation);
        y = low(firstPick:cfg.ddcDecimation:end);
        assert(fwrite(fidOut,y,'single')==numel(y),'Incomplete AWG timing cache write.');
        rawOffset = rawOffset+numel(raw);
        nSamples = nSamples+numel(y);
    end
    clear cleanupIn cleanupOut;
    meta = struct('sourceFile',inputCsv,'sourceBytes',source.bytes, ...
        'sourceDatenum',source.datenum,'sourceColumn',4, ...
        'cacheVersion',cfg.awgTimingCacheVersion, ...
        'FsIn_Hz',cfg.FsAdc_Hz,'FsOut_Hz',cfg.FsCache_Hz, ...
        'lowpassOrder',cfg.awgTimingLowpassOrder, ...
        'lowpassCutoff_Hz',cfg.awgTimingLowpassCutoff_Hz, ...
        'lowpassKaiserBeta',cfg.awgTimingLowpassKaiserBeta, ...
        'dcBlockPole',cfg.awgTimingDcBlockPole, ...
        'rawRows',rawOffset,'nSamples',nSamples, ...
        'rawMean',rawSum/max(rawOffset,1), ...
        'rawRms',sqrt(rawPower/max(rawOffset,1)));
    save(metaFile,'meta');
    [x,meta]=read_timing_samples_local(cacheFile,meta,cfg);
end

function [x,meta]=read_timing_samples_local(cacheFile,meta,cfg)
    fid = fopen(cacheFile,'r','ieee-le');
    if fid < 0, error('Cannot reopen %s',cacheFile); end
    cleanup = onCleanup(@() fclose(fid));
    xCache = fread(fid,meta.nSamples,'single=>single');
    if numel(xCache) ~= meta.nSamples
        error('Column-4 timing cache ended prematurely.');
    end
    x = single(resample(xCache,4,5));
    clear xCache;
    meta.FsCache_Hz = cfg.FsCache_Hz;
    meta.FsProcess_Hz = cfg.FsProcess_Hz;
    meta.nProcessSamples = numel(x);
    meta.finalRateConversion = ...
        '500MSa/s_TO_400MSa/s_RESAMPLE_4_OVER_5';
end

function samples = read_csv_column_local(fid,formatSpec,blockRows)
    % Limit the parser to complete rows from a bounded byte buffer. Keep
    % the original DSP block length for filtering and carrier estimation.
    samples = zeros(blockRows,1);
    count = 0;
    while count < blockRows
        bytes = fread(fid,2^20,'*uint8');
        if isempty(bytes), break; end
        stops = find(bytes==10);
        nRows = numel(stops) + (feof(fid) && bytes(end)~=10);
        assert(nRows>0,'Missing newline or oversized CSV row.');
        n = min(nRows,blockRows-count);
        if n>numel(stops), last=numel(bytes); else, last=stops(n); end
        if last < numel(bytes)
            % Binary mode keeps byte offsets exact for both LF and CRLF.
            assert(fseek(fid,last-numel(bytes),'cof')==0,'Cannot resume CSV input.');
        end
        part = textscan(char(bytes(1:last).'),formatSpec,n,'Delimiter',',', ...
            'CollectOutput',true,'ReturnOnError',false);
        values = part{1};
        assert(numel(values)==n && all(isfinite(values)), ...
            'Missing or nonfinite samples would break the acquisition time grid.');
        samples(count+(1:n)) = values;
        count = count+n;
    end
    if count < blockRows, samples = samples(1:count); end
end
