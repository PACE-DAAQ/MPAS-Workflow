#!/bin/csh -f

# (C) Copyright 2023 UCAR
#
# This software is licensed under the terms of the Apache Licence Version 2.0
# which can be obtained at http://www.apache.org/licenses/LICENSE-2.0.

date

# Process arguments
# =================
# ArgMember: int, ensemble member [>= 1]
set ArgMember = "$1"

# ArgFCLengthHR: int, total forecast duration (hr)
set ArgFCLengthHR = "$2"

# ArgFCIntervalHR: int, forecast output interval (hr)
set ArgFCIntervalHR = "$3"

# ArgIAU: bool, whether to engage IAU (True/False)
set ArgIAU = "$4"

# ArgMesh: str, mesh name, one of model.meshes, not currently used
set ArgMesh = "$5"

# ArgDACycling: whether the initial forecast state is a DA analysis (True/False)
set ArgDACycling = "$6"

# ArgDeleteZerothForecast: whether to delete zeroth-hour forecast (True/False)
set ArgDeleteZerothForecast = "$7"

# ArgUpdateSea: whether to update the sea surface fields with values from an external analysis (True/False)
set ArgUpdateSea = "$8"

# ArgWorkDir: where the forecast will be executed
set ArgWorkDir = "$9"

# ArgICStateDir: where the initial condition state is located
set ArgICStateDir = "$10"

# ArgICStatePrefix: prefix of the initial condition state
set ArgICStatePrefix = "$11"

# UPDATE ATM from COLD-START FROM IC: BOOL
set updateATMVarsFromCold = "$12"

# ArgRestartInterval: str, MPAS output_interval for the restart stream.
# Per-application on purpose: this script serves both the 6-hourly cycling
# Forecast and the far longer ExtendedForecast, which share one streams template.
# "none" (the default everywhere) writes no restart at all; "final_only" leaves a
# single continuation point at the end; an interval such as "5_00:00:00" writes
# them periodically. Empty is treated as "none" so older callers passing 12
# arguments keep working.
set ArgRestartInterval = "$13"
if ( "$ArgRestartInterval" == "" ) set ArgRestartInterval = none

# ArgEmissionRole: str, optional; "central" (default) or "ensemble". The explicit role
# protects central member 1 from ensemble-only inventory routing.
set ArgEmissionRole = "$14"
if ( "$ArgEmissionRole" == "" ) set ArgEmissionRole = central
if ( "$ArgEmissionRole" != "central" && "$ArgEmissionRole" != "ensemble" ) then
  echo "ERROR: invalid emission role $ArgEmissionRole"
  exit 1
endif

# ArgSurfaceUpdateFile: str, optional time-varying surface (sst, xice) file, read through
# the surface stream every ArgSurfaceInputInterval when ArgUpdateSea is True. Empty keeps
# the per-cycle external-analysis surface fields (initial_only).
set ArgSurfaceUpdateFile = "$15"
# ArgSurfaceInputInterval: str, MPAS input_interval for ArgSurfaceUpdateFile
set ArgSurfaceInputInterval = "$16"
if ( "$ArgSurfaceInputInterval" == "" ) set ArgSurfaceInputInterval = 24:00:00

## arg checks
set test = `echo $ArgMember | grep '^[0-9]*$'`
set isNotInt = ($status)
if ( $isNotInt ) then
  echo "ERROR in $0 : ArgMember ($ArgMember) must be an integer" > ./FAIL
  exit 1
endif
if ( $ArgMember < 1 ) then
  echo "ERROR in $0 : ArgMember ($ArgMember) must be > 0" > ./FAIL
  exit 1
endif

# Setup environment
# =================
source config/tools.csh
source config/auto/build.csh
source config/auto/experiment.csh
source config/auto/externalanalyses.csh
source config/auto/members.csh
source config/auto/model.csh
if ( -e config/auto/ensembleforecast.csh ) source config/auto/ensembleforecast.csh
source config/auto/invariantstream.csh
source config/auto/workflow.csh
# Guarded because only suites that construct an Emissions component generate this file;
# without it $?emissionsMode below is always 0 and workflow-mode emissions silently fall
# back to the prebuilt EmissionDir, i.e. this whole feature is a no-op at runtime.
if ( -e config/auto/emissions.csh ) source config/auto/emissions.csh
set yymmdd = `echo ${CYLC_TASK_CYCLE_POINT} | cut -c 1-8`
set hh = `echo ${CYLC_TASK_CYCLE_POINT} | cut -c 10-11`
set thisCycleDate = ${yymmdd}${hh}
set thisValidDate = ${thisCycleDate}
set emissionYear = `echo ${thisCycleDate} | cut -c 1-4`

# substitute thisCycleDate/thisValidDate in ArgWorkDir and ArgICStateDir as needed
set self_WorkDir = ${ExperimentDirectory}/`echo "${ArgWorkDir}" \
  | sed 's@{{thisCycleDate}}@'${thisCycleDate}'@' \
  `

source ./bin/getCycleVars.csh

# Resolve ArgICStateDir AFTER getCycleVars.csh, which is what defines
# prevCycleDate. A forecast-only cycle takes its IC from the PREVIOUS cycle's
# own forecast (CyclingFC/{{prevCycleDate}}), unlike a DA cycle whose IC is this
# cycle's analysis -- so {{prevCycleDate}} has to be substitutable here. It was
# not: only thisCycleDate/thisValidDate were handled, and the substitution ran
# before prevCycleDate existed. The template then survived into the path, tcsh
# stripped the braces, and the IC symlink pointed at a literal
# ".../CyclingFC/prevCycleDate/..." -- a dangling link that surfaced far away as
# copy_mpas_vars.py failing to open <icFile>_tmp.
set self_icStateDir = ${ExperimentDirectory}/`echo "${ArgICStateDir}" \
  | sed 's@{{thisCycleDate}}@'${thisCycleDate}'@' \
  | sed 's@{{thisValidDate}}@'${thisValidDate}'@' \
  | sed 's@{{prevCycleDate}}@'${prevCycleDate}'@' \
  `

# In workflow-native mode, PrepareEmissions has already staged an experiment-local
# directory for this mesh. Preserve Build.EmissionDir in prebuilt mode.
if ( $?emissionsMode ) then
  if ( "$emissionsMode" == "workflow" ) then
    set EmissionDir = "${ExperimentDirectory}/${EmissionsWorkDir}"
    # PrepareEmissions stages/generates the four-field PRM fire-statistics file in the same
    # experiment-local directory, so variable-resolution runs are self-contained.
    set PRMAreaDir = "${ExperimentDirectory}/${EmissionsWorkDir}"
  endif
endif

# nCells
if ("$ArgMesh" == "$outerMesh") then
  set nCells = $nCellsOuter
  set meshRatio = $meshRatioOuter
  set TimeStep = $TimeStepOuter
  set DiffusionLengthScale = $DiffusionLengthScaleOuter
  set RadiationLWInterval = $RadiationLWIntervalOuter
  set RadiationSWInterval = $RadiationSWIntervalOuter
  set PhysicsSuite = $PhysicsSuiteOuter
  set Microphysics = $MicrophysicsOuter
  set Convection = $ConvectionOuter
  set PBL = $PBLOuter
  set Gwdo = $GwdoOuter
  set RadiationCloud = $RadiationCloudOuter
  set RadiationLW = $RadiationLWOuter
  set RadiationSW = $RadiationSWOuter
  set SfcLayer = $SfcLayerOuter
  set LSM = $LSMOuter
# not used presently
#else if ("$ArgMesh" == "$innerMesh") then
#  set nCells = $nCellsInner
#else if ("$ArgMesh" == "$ensembleMesh") then
#  set nCells = $nCellsEnsemble
endif

# initialState
set icFileExt = ${thisMPASFileDate}.nc
set initialState = ${self_icStateDir}/${ArgICStatePrefix}.${icFileExt}

# use previously generated init file for invariant stream
set InvariantFieldsFile = ${InvariantFieldsDirOuter}/${InvariantFieldsFileOuter}

echo "WorkDir = ${self_WorkDir}"
mkdir -p ${self_WorkDir}
cd ${self_WorkDir}

# Input parameters can further change for the first DA cycle inside this script.
set self_FCIntervalHR = ${ArgFCIntervalHR}
set self_FCLengthHR   = ${ArgFCLengthHR}
set StartDate = ${thisMPASNamelistDate}


# ================================================================================================

## initial forecast file
set icFile = ${ICFilePrefix}.${icFileExt}
if( -e ${icFile} ) rm ./${icFile}
ln -sfv ${initialState} ./${icFile}

## invariant fields file
rm ${localInvariantFieldsPrefix}*.nc
rm ${localInvariantFieldsPrefix}*.nc-lock
set localInvariantFieldsFile = ${localInvariantFieldsFileOuter}
rm ${localInvariantFieldsFile}
ln -sfv ${InvariantFieldsFile} ${localInvariantFieldsFile}${OrigFileSuffix}
cp -v ${InvariantFieldsFile} ${localInvariantFieldsFile}

# We can start IAU only from the second DA cycle (otherwise, 3hrly background forecast is not available yet.)
set self_IAU = False
set firstIAUDate = `$advanceCYMDH ${FirstCycleDate} ${self_FCIntervalHR}`
if ($thisValidDate >= $firstIAUDate) then
  set self_IAU = ${ArgIAU}
endif
if ( ${self_IAU} == True ) then
  set IAUDate = `$advanceCYMDH ${thisCycleDate} -${self_FCIntervalHR}`
  setenv IAUDate ${IAUDate}
  set BGFileExt = `$TimeFmtChange ${IAUDate}`.00.00.nc    # analysis - 3h [YYYY-MM-DD_HH.00.00]
  set BGFile   = ${prevCyclingFCDir}/${FCFilePrefix}.${BGFileExt}    # mpasout at (analysis - 3h)
  set BGFileA  = ${CyclingDAInDir}/${BGFilePrefix}.${icFileExt}	  # bg at the analysis time
  echo "" 
  echo "IAU needs two background files:"
  echo "IC: ${BGFile}"
  echo "bg: ${BGFileA}"

  if ( -e ${BGFile} && -e ${BGFileA} ) then
    mv ./${icFile} ${icFile}_nonIAU

    echo "IAU starts from ${IAUDate}."
    set StartDate  = `$TimeFmtChange ${IAUDate}`:00:00      # YYYYMMDDHH => YYYY-MM-DD_HH:00:00
    # Compute analysis increments (AmB)
    ln -sfv ${initialState} ${ANFilePrefix}.${icFileExt}    # an.YYYY-MM-DD_HH.00.00.nc
    ln -sfv ${BGFileA}      ${BGFilePrefix}.${icFileExt}    # bg.YYYY-MM-DD_HH.00.00.nc
    setenv myCommand "${create_amb_in_nc} ${thisValidDate}" # ${IAU_window_s}"
    echo "$myCommand"
    ${myCommand}
    set famb = AmB.`$TimeFmtChange ${IAUDate}`.00.00.nc
    ls -lL $famb || exit 1
    # Initial condition (mpasin.YYYY-MM-DD_HH.00.00.nc)
    ln -sfv ${BGFile} ${ICFilePrefix}.${BGFileExt} || exit 1
  else		# either analysis or background does not exist; IAU is off.
    echo "IAU is enabled, but one of two input files is missing."
    echo "Thus IAU is turned off at this cycle and the forecast is initialized at ${thisValidDate}."
    set self_IAU = False
    set self_FCLengthHR = ${CyclingWindowHR}
  endif
endif

## link MPAS mesh graph info
rm ./x${meshRatio}.${nCells}.graph.info*
ln -sfv $GraphInfoDir/x${meshRatio}.${nCells}.graph.info* .

## link lookup tables
# may need to check if TBL for NOAHMP is explicitly set here..
foreach fileGlob ($MPASLookupFileGlobs)
  rm ./*${fileGlob}
  ln -sfv ${MPASLookupDir}/*${fileGlob} .
end

## A separate forecast build (e.g. gocartMPAS) ships tables the bundle does not,
## such as CCN_ACTIVATE_DATA for mp_thompson_gocart2G. Link them over the bundle's.
if ( $?ForecastLookupDir ) then
  if ( "${ForecastLookupDir}" != "" ) then
    foreach fileGlob ($MPASLookupFileGlobs)
      ln -sfv ${ForecastLookupDir}/*${fileGlob} .
    end
  endif
endif

if (${Microphysics} == 'mp_thompson' ||${Microphysics} == 'mp_thompson_gocart2G' ) then # a
  ln -svf $MPThompsonTablesDir/* .
endif

# #
# Link files required for gocart2g
ln -sfv ${EmissionDir}/* .
ln -sfv ${BackgroundLUTDir}/* . # this may be required for init_atmosphere, not atmosphere

# Validate the scenario-selected GOCART2G optics tables before linking.
# The corresponding variables are exported from model.yaml via config/auto/model.csh.
set requiredOptics = ( \
  "${opticsBc}" "${opticsBcRrtmg}" \
  "${opticsOc}" "${opticsOcRrtmg}" \
  "${opticsBrc}" "${opticsBrcRrtmg}" \
  "${opticsDu}" "${opticsDuRrtmg}" \
  "${opticsSs}" "${opticsSsRrtmg}" \
  "${opticsSu}" "${opticsSuRrtmg}" \
  "${opticsNi}" "${opticsNiRrtmg}" \
)
foreach opticsFile ( ${requiredOptics} )
  if ( ! -e "${OpticsDir}/${opticsFile}" ) then
    echo "$0 (ERROR): required GOCART2G optics file not found: ${OpticsDir}/${opticsFile}" > ./FAIL
    exit 1
  endif
end
ln -sfv ${OpticsDir}/* .

# Link PRM (plume rise model) static AREA input (always used by the forecast template).
# In workflow-native mode PrepareEmissions has already merged the prebuilt PRM files into
# the same experiment-local directory as the emissions, and the block above points both
# EmissionDir and PRMAreaDir at it -- so the emission glob has already linked them and
# repeating the glob only re-links the same files. Guard rather than drop the line: in
# prebuilt mode the two remain distinct (Build.EmissionDir vs Build.PRMAreaDir).
if ( "${PRMAreaDir}" != "${EmissionDir}" ) then
  ln -sfv ${PRMAreaDir}/* .
endif


## link stream_list configs
foreach staticfile ( \
stream_list.${MPASCore}.surface \
stream_list.${MPASCore}.diagnostics \
)
  if( -e $staticfile ) rm ./$staticfile
  ln -sfv $ModelConfigDir/forecast/$staticfile .
end

## The da_state list is ASSEMBLED rather than linked, because some of its fields
## exist only in a GOCART2G build. A name the Registry does not define is fatal,
## not ignored: xml_stream_parser.c reads this file line by line and any
## stream_mgr_add_field_c error sets *status = 1 and aborts the parse. So a stock
## executable must not be handed chemistry field names.
##
## Base list first, then the GOCART-only additions when chemistry is active. A
## copy, not a symlink, since it is built per run; and concatenation rather than
## two complete lists, so the shared fields have exactly one definition and cannot
## drift apart.
set dastateList = stream_list.${MPASCore}.dastate
if( -e $dastateList ) rm ./$dastateList
cp $ModelConfigDir/forecast/$dastateList ./$dastateList
if ( "$PhysicsSuite" == "MPAS-GOCART2G" ) then
  if ( -e $ModelConfigDir/forecast/${dastateList}.gocart2G ) then
    cat $ModelConfigDir/forecast/${dastateList}.gocart2G >> ./$dastateList
    echo "$0 (INFO): added GOCART2G fields to ${dastateList}"
  endif
endif

## copy/modify dynamic streams file
if( -e ${StreamsFile}) rm ${StreamsFile}
cp -v $ModelConfigDir/forecast/${StreamsFile} ./${StreamsFile}
sed -i 's@{{nCells}}@'${nCells}'@' ${StreamsFile}
sed -i 's@{{outputInterval}}@'${self_FCIntervalHR}':00:00@' ${StreamsFile}
# Reject a value MPAS cannot parse here, where the message is readable, rather
# than letting the stream manager fail inside the batch job.
set rIntOK = `echo "${ArgRestartInterval}" | grep -cE '^(none|final_only|initial_only|[0-9]+_[0-9]{2}:[0-9]{2}:[0-9]{2}|[0-9]{2}:[0-9]{2}:[0-9]{2})$'`
if ( ${rIntOK} != 1 ) then
  echo "ERROR in $0 : ArgRestartInterval ('${ArgRestartInterval}') is not a valid MPAS output_interval;" > ./FAIL
  echo "  expected none | final_only | initial_only | D_HH:MM:SS | HH:MM:SS" >> ./FAIL
  cat ./FAIL
  exit 1
endif
sed -i 's@{{restartInterval}}@'${ArgRestartInterval}'@' ${StreamsFile}
sed -i 's@{{InvariantFieldsPrefix}}@'${localInvariantFieldsPrefix}'@' ${StreamsFile}
sed -i 's@{{ICFilePrefix}}@'${ICFilePrefix}'@' ${StreamsFile}
sed -i 's@{{FCFilePrefix}}@'${FCFilePrefix}'@' ${StreamsFile}
sed -i 's@{{PRECISION}}@'${model__precision}'@' ${StreamsFile}

## resolve the PRM (plume rise model) AREA filename (mesh-tokenized) into the streams file
set emissionGrid = "x${meshRatio}.${nCells}"
## {{period}} must be resolved HERE, not in SetStreamsVariant.csh: that file is
## sourced further down, by which point this expansion has already happened and a
## literal {{period}} would be baked into the filename. Same fallback rule as
## there -- an unset emission period means the product covers a whole year.
set emissionPeriod = "${emissionYear}"
if ( $?EmissionPeriod ) then
  if ( "$EmissionPeriod" != "" ) set emissionPeriod = "${EmissionPeriod}"
endif
set prmAreaFile = `echo "${PRMAreaFile}" | sed 's@{{nCells}}@'${nCells}'@' | sed 's@{{year}}@'${emissionYear}'@' | sed 's@{{period}}@'${emissionPeriod}'@' | sed 's@{{grid}}@'${emissionGrid}'@'`
sed -i 's@{{prmArea}}@'${prmAreaFile}'@' ${StreamsFile}

## select GOCART emission inventories (anth/biog/biob) and substitute the {{...}} emission placeholders
## 'exit' inside a sourced csh file does not terminate the sourcing script, so
## SetStreamsVariant.csh's failures must be detected through its ./FAIL sentinel.
## Without this an unknown variant leaves {{anthBC}}/{{biobBC}}/... literal in the
## streams file and the task reports success until MPAS fails opening the name.
rm -f ./FAIL
if ( $?onlineEmissionFactors ) then
  if ( "$onlineEmissionFactors" == "True" ) then
    if ( ! $?nEnsFCMembers ) set nEnsFCMembers = 0
    python3 ${mainScriptDir}/tools/emission_members.py --table "$emissionMemberTable" --count $nEnsFCMembers --role $ArgEmissionRole --member $ArgMember --dust $dustEmissionFactor --seasalt $seasaltEmissionFactor --fire $fireEmissionFactor --csh emission_member.csh
    if ( $status != 0 ) then
      echo "ERROR: invalid emission member configuration" > ./FAIL
      exit 1
    endif
    source emission_member.csh
  endif
endif

source ${mainScriptDir}/bin/SetStreamsVariant.csh
if ( -e ./FAIL ) then
  echo "ERROR ${0}: SetStreamsVariant.csh failed for the forecast streams file"
  exit 1
endif

## Update sea-surface variables from GFS/GEFS analyses
set localSeaUpdateFile = x${meshRatio}.${nCells}.sfc_update.nc
sed -i 's@{{surfaceUpdateFile}}@'${localSeaUpdateFile}'@' ${StreamsFile}

if ("${ArgUpdateSea}" == True) then
if ( "${ArgSurfaceUpdateFile}" != "" ) then
  ## time-varying surface file (e.g. daily sst/xice over the campaign window)
  if ( ! -e "${ArgSurfaceUpdateFile}" ) then
    echo "$0 (ERROR): surface update file not found (${ArgSurfaceUpdateFile})" >> ./FAIL
    exit 1
  endif
  ln -sfv ${ArgSurfaceUpdateFile} ./${localSeaUpdateFile}
  set surfaceInputInterval = ${ArgSurfaceInputInterval}
else
  ## sea/ocean surface files
  # TODO: move sea directory configuration to yamls
  setenv seaMaxMembers 20
  set EADir = ${ExperimentDirectory}/`echo "${ExternalAnalysesDirOuter}" \
    | sed 's@{{thisValidDate}}@'${thisValidDate}'@' \
    `
  setenv deterministicSeaAnaDir ${EADir}
  setenv deterministicSeaMemFmt " "
  setenv deterministicSeaFilePrefix x${meshRatio}.${nCells}.init

  # need to change to mainScriptDir to source firstbackground
  # TODO: remove this dependence
  cd ${mainScriptDir}
  source config/auto/firstbackground.csh
  cd -

  if ( $nMembers > 1 && "$firstbackground__resource" == "PANDAC.LaggedGEFS" ) then
    # using member-specific sst/xice data from GEFS, only works for this special case
    # 60km and 120km
    setenv SeaAnaDir /glade/campaign/mmm/parc/liuz/pandac_common/fixed_input/GEFS/surface/000hr/${model__precision}/${thisValidDate}
    setenv seaMemFmt "/{:02d}"
    setenv SeaFilePrefix x${meshRatio}.${nCells}.sfc_update
  else
    # otherwise use deterministic analysis for all members
    # 60km and 120km

    # IAU starts the model before the 'current' analysis time, so we need to get
    # the previous analysis for sea surface fields
    if ( ${self_IAU} == True ) then
      set lastEADir = ${ExperimentDirectory}/`echo "${ExternalAnalysesDirOuter}" \
        | sed 's@{{thisValidDate}}@'${prevCycleDate}'@' \
        `
      setenv SeaAnaDir ${lastEADir}
      setenv SeaFilePrefix ${deterministicSeaFilePrefix}.${prevMPASFileDate}
    else
      setenv SeaAnaDir ${deterministicSeaAnaDir}
      setenv SeaFilePrefix ${deterministicSeaFilePrefix}
    endif
    setenv seaMemFmt "${deterministicSeaMemFmt}"
  endif

  # first try member-specific state file (central GFS state when ArgMember==0)
  set seaMemDir = `${memberDir} 2 $ArgMember "${seaMemFmt}" -m ${seaMaxMembers}`
  # surface update file
  if ( ${self_IAU} == True ) then
    set SeaFile = ${SeaAnaDir}${seaMemDir}/${SeaFilePrefix}.nc
  else
    set SeaFile = ${SeaAnaDir}${seaMemDir}/${SeaFilePrefix}.${icFileExt}
  endif

  ln -sfv ${SeaFile} ./${localSeaUpdateFile}
  set brokenLinks=( `find ${localSeaUpdateFile} -mindepth 0 -maxdepth 0 -type l -exec test ! -e {} \; -print` )
  set broken=0
  foreach l ($brokenLinks)
    @ broken++
  end

  #if link broken
  if ( $broken > 0 ) then
    echo "$0 (WARNING): file link broken to ${SeaFile}" >> ./WARNING

    # otherwise try deterministic state file
    set SeaFile = ${deterministicSeaAnaDir}/${deterministicSeaFilePrefix}.${icFileExt}
    ln -sfv ${SeaFile} ./${localSeaUpdateFile}
    set brokenLinks=( `find ${localSeaUpdateFile} -mindepth 0 -maxdepth 0 -type l -exec test ! -e {} \; -print` )
    set broken=0
    foreach l ($brokenLinks)
      @ broken++
    end

    #if link broken
    if ( $broken > 0 ) then
      echo "$0 (ERROR): file link broken to ${SeaFile}" >> ./FAIL
      exit 1
    endif
  endif

  set surfaceInputInterval = initial_only
endif
  # determine sea-update precision
  ncdump -h ${localSeaUpdateFile} | grep sst | grep double
  if ($status == 0) then
    set surfacePrecision=double
  else
    ncdump -h ${localSeaUpdateFile} | grep sst | grep float
    if ($status == 0) then
      set surfacePrecision=single
    else
      echo "$0 (ERROR): cannot determine surface input precision (${localSeaUpdateFile})" > ./FAIL
      exit 1
    endif
  endif
  sed -i 's@{{surfacePrecision}}@'${surfacePrecision}'@' ${StreamsFile}
  sed -i 's@{{surfaceInputInterval}}@'${surfaceInputInterval}'@' ${StreamsFile}
else
  sed -i 's@{{surfacePrecision}}@'${model__precision}'@' ${StreamsFile}
  sed -i 's@{{surfaceInputInterval}}@none@' ${StreamsFile}
endif

## copy/modify dynamic namelist
if( -e ${NamelistFile}) rm ${NamelistFile}
cp -v $ModelConfigDir/forecast/$NamelistFile .
sed -i 's@startTime@'${StartDate}'@' $NamelistFile
sed -i 's@fcLength@'${self_FCLengthHR}':00:00@' $NamelistFile
sed -i 's@nCells@'${nCells}'@' $NamelistFile
sed -i 's@{{meshRatio}}@'${meshRatio}'@' $NamelistFile
sed -i 's@modelDT@'${TimeStep}'@' $NamelistFile
sed -i 's@diffusionLengthScale@'${DiffusionLengthScale}'@' $NamelistFile
set configDODACycling = `echo "$ArgDACycling" | sed 's/\(.*\)/\L\1/'` # converts to lower-case
sed -i 's@configDODACycling@'${configDODACycling}'@' $NamelistFile
# Keep the namelist SST switch consistent with the surface stream: true only when a
# time-varying surface file is read (ArgUpdateSea True with ArgSurfaceUpdateFile),
# false otherwise, whatever the template says. A template that sets
# config_sst_update = true while the surface stream input_interval is 'none'
# (ArgUpdateSea False, e.g. ColdForecast) makes physics_run_init abort in
# mpas_set_timeInterval while parsing 'none' as an alarm interval.
if ("${ArgUpdateSea}" == True && "${ArgSurfaceUpdateFile}" != "") then
  sed -i 's@config_sst_update *=.*@config_sst_update          = true@' $NamelistFile
else
  sed -i 's@config_sst_update *=.*@config_sst_update          = false@' $NamelistFile
endif
if ( ${self_IAU} == True ) then
  sed -i 's@{{IAU}}@on@' $NamelistFile
  echo "$0 (INFO): IAU is turned on."
else
  sed -i 's@{{IAU}}@off@' $NamelistFile
  echo "$0 (INFO): IAU is turned off."
endif

## modify namelist physics
sed -i 's@radtlwInterval@'${RadiationLWInterval}'@' $NamelistFile
sed -i 's@radtswInterval@'${RadiationSWInterval}'@' $NamelistFile
sed -i 's@physicsSuite@'${PhysicsSuite}'@' $NamelistFile
sed -i 's@micropScheme@'${Microphysics}'@' $NamelistFile
sed -i 's@convectionScheme@'${Convection}'@' $NamelistFile
sed -i 's@pblScheme@'${PBL}'@' $NamelistFile
sed -i 's@gwdoScheme@'${Gwdo}'@' $NamelistFile
sed -i 's@radtCldScheme@'${RadiationCloud}'@' $NamelistFile
sed -i 's@radtLWScheme@'${RadiationLW}'@' $NamelistFile
sed -i 's@radtSWScheme@'${RadiationSW}'@' $NamelistFile
sed -i 's@sfcLayerScheme@'${SfcLayer}'@' $NamelistFile
sed -i 's@lsmScheme@'${LSM}'@' $NamelistFile

## GOCART2G optics filenames selected through model.yaml / config/auto/model.csh
sed -i 's@{{opticsBc}}@'${opticsBc}'@' $NamelistFile
sed -i 's@{{opticsBcRrtmg}}@'${opticsBcRrtmg}'@' $NamelistFile
sed -i 's@{{opticsOc}}@'${opticsOc}'@' $NamelistFile
sed -i 's@{{opticsOcRrtmg}}@'${opticsOcRrtmg}'@' $NamelistFile
sed -i 's@{{opticsBrc}}@'${opticsBrc}'@' $NamelistFile
sed -i 's@{{opticsBrcRrtmg}}@'${opticsBrcRrtmg}'@' $NamelistFile
sed -i 's@{{opticsDu}}@'${opticsDu}'@' $NamelistFile
sed -i 's@{{opticsDuRrtmg}}@'${opticsDuRrtmg}'@' $NamelistFile
sed -i 's@{{opticsSs}}@'${opticsSs}'@' $NamelistFile
sed -i 's@{{opticsSsRrtmg}}@'${opticsSsRrtmg}'@' $NamelistFile
sed -i 's@{{opticsSu}}@'${opticsSu}'@' $NamelistFile
sed -i 's@{{opticsSuRrtmg}}@'${opticsSuRrtmg}'@' $NamelistFile
sed -i 's@{{opticsNi}}@'${opticsNi}'@' $NamelistFile
sed -i 's@{{opticsNiRrtmg}}@'${opticsNiRrtmg}'@' $NamelistFile

## PRM (plume rise model) flags -> Fortran logicals (lower-case True/False from config/auto/model.csh)
set prmBburn = `echo "${doBburnPrm}" | tr '[A-Z]' '[a-z]'`
set prmFRP   = `echo "${doFrp}" | tr '[A-Z]' '[a-z]'`
sed -i 's@PRMbburnFlag@'${prmBburn}'@' $NamelistFile
sed -i 's@PRMfrpFlag@'${prmFRP}'@' $NamelistFile
# optional PRM settings (r6 plume-rise fixes); each is written only when it differs from the model default
set prmFlamefrac = 1.0
set prmSmold = False
set prmDiurnal = False
# The local names must differ from the environment names set in config/auto/model.csh: in tcsh a
# shell variable hides an environment variable of the same name, so "set prmSmoldZmin = 0.0" would make
# $prmSmoldZmin read 0.0 even when the scenario sets 200.
set prmZminArg = 0.0
if ( $?prmFlamefracFactor ) set prmFlamefrac = "$prmFlamefracFactor"
if ( $?prmSmoldPbl ) set prmSmold = "$prmSmoldPbl"
if ( $?prmFiresizeDiurnal ) set prmDiurnal = "$prmFiresizeDiurnal"
if ( $?prmSmoldZmin ) set prmZminArg = "$prmSmoldZmin"
python3 ${mainScriptDir}/tools/prm_namelist.py --namelist $NamelistFile --flamefrac-factor $prmFlamefrac --smold-pbl $prmSmold --firesize-diurnal $prmDiurnal --smold-zmin $prmZminArg
if ( $status != 0 ) then
  echo "ERROR: plume-rise namelist generation failed" > ./FAIL
  exit 1
endif
# check that every requested non-default plume-rise option reached the namelist
python3 ${mainScriptDir}/tools/prm_namelist.py --check --namelist $NamelistFile --flamefrac-factor $prmFlamefrac --smold-pbl $prmSmold --firesize-diurnal $prmDiurnal --smold-zmin $prmZminArg
if ( $status != 0 ) then
  echo "ERROR: plume-rise options missing from $NamelistFile" > ./FAIL
  exit 1
endif
if ( $?selectedDustFactor ) then
  set maringFlag = False
  if ( $?dustMaringCorrection ) set maringFlag = "$dustMaringCorrection"
  python3 ${mainScriptDir}/tools/emission_members.py --dust $selectedDustFactor --seasalt $selectedSeasaltFactor --fire $selectedFireFactor --maring $maringFlag --namelist $NamelistFile
  if ( $status != 0 ) then
    echo "ERROR: emission-factor namelist generation failed" > ./FAIL
    exit 1
  endif
endif


# Opt-in only: old model executables never see the new namelist key/stream.
if ( $?emissionsPrmVegetation ) then
  if ( "$emissionsPrmVegetation" == "True" ) then
    if ( "$doBburnPrm" != "True" ) then
      echo "ERROR: source vegetation requires plume rise" > ./FAIL
      exit 1
    endif
    set sourceVegetationInput = "${PRMAreaDir}/${emissionsPrmVegetationFile}"
    if ( $?emissionsPrmVegetationConfig ) then
      if ( "$emissionsPrmVegetationConfig" != "" ) then
        set sourceVegetationInput = "${PRMAreaDir}/prm_support/vegetation.nc"
        if ( ! -f "${PRMAreaDir}/prm_support/validated.json" || ! -f "${PRMAreaDir}/prm_support/fire_size.nc" ) then
          echo "ERROR: prepared PRM support package is missing" > ./FAIL
          exit 1
        endif
        ln -sf "${PRMAreaDir}/prm_support/fire_size.nc" "$prmAreaFile"
        if ( $status != 0 ) exit 1
      endif
    endif
    ( source ${mainScriptDir}/config/environmentEmissions.csh >& /dev/null ; \
      python3 ${mainScriptDir}/tools/configure_prm_source_vegetation.py \
      --input "$sourceVegetationInput" --fire-size "$prmAreaFile" \
      --namelist "$NamelistFile" --streams "$StreamsFile" --ncells "$nCells" --mesh "$localInvariantFieldsFile" \
      --start "$StartDate" --hours "$self_FCLengthHR" )
    if ( $status != 0 ) then
      echo "ERROR: invalid PRM source vegetation input" > ./FAIL
      exit 1
    endif
  endif
endif

## When plume rise is enabled, confirm the staged PRM file really provides the four
## prm_lowbc_* fields. MPAS_streamAddField ignores variables it cannot find, so a
## PRM file carrying the older area_biob_modis names is accepted silently and the
## plume-rise model then runs with firesize/frp identically zero -- a no-op that is
## indistinguishable from a working run in the logs.
if ( "${doBburnPrm}" == "True" ) then
  if ( $?PYTHONPATH ) then
    setenv PYTHONPATH "${mainScriptDir}/tools:${PYTHONPATH}"
  else
    setenv PYTHONPATH "${mainScriptDir}/tools"
  endif
  # Names alone are not enough: an all-zero PRM file makes the plume-rise model a
  # no-op indistinguishable from a working run, so require real fire input.
  # frp_* is only read by the model when config_do_FRP is true.
  set prmNonZero = "firesize_biob_modis_avg"
  if ( "${doFrp}" == "True" ) set prmNonZero = "${prmNonZero},frp_biob_modis_avg"
  # Run the check under the emissions python: the forecast task's environment is
  # the JEDI stack, whose netCDF4/numpy are ABI-incompatible ("numpy.dtype size
  # changed"), which would make every inspection fail. The subshell keeps the
  # conda/module changes from leaking into the model run.
  ( source ${mainScriptDir}/config/environmentEmissions.csh >& /dev/null ; \
    python3 -m mpas_emissions.validate_streams ${StreamsFile} --directory . --only-prm --require-nonzero "${prmNonZero}" )
  if ( $status != 0 ) then
    echo "ERROR ${0}: plume rise is enabled but the staged PRM file does not provide usable prm_lowbc_* fire input" > ./FAIL
    exit 1
  endif
endif

if ( ${ArgFCLengthHR} == 0 ) then
  ## zero-length forecast case (NOT CURRENTLY USED)
  rm ./${icFile}_tmp
  mv ./${icFile} ./${icFile}_tmp
  rm ${FCFilePrefix}.${icFileExt}
  cp ${icFile}_tmp ${FCFilePrefix}.${icFileExt}
  rm ./${DIAGFilePrefix}.${icFileExt}
  ln -sfv ${self_icStateDir}/${DIAGFilePrefix}.${icFileExt} ./
else
  ## remove previously generated forecasts
  set fcDate = `$advanceCYMDH ${thisValidDate} ${self_FCIntervalHR}`
  set finalFCDate = `$advanceCYMDH ${thisValidDate} ${self_FCLengthHR}`
  while ( ${fcDate} <= ${finalFCDate} )
    set fcFileDate  = `$TimeFmtChange ${fcDate}`
    set fcFile = ${FCFilePrefix}.${fcFileDate}.00.00.nc

    if( -e ${fcFile} ) rm ${fcFile}

    set fcDate = `$advanceCYMDH ${fcDate} ${self_FCIntervalHR}`
    setenv fcDate ${fcDate}
  end

  # Run the executable
  # ==================
  # load Forecast environment here to avoid conflict between multiple python versions
  cd ${mainScriptDir}
  source config/environmentForecast.csh
  cd -

if ("${updateATMVarsFromCold}" == True) then
  echo "RUN PYTHON TO UPDATE ATM & BACKGROUNDS from COLD-START IC"
  # forecast 
  mv ${icFile} ${icFile}_tmp
  cp -rL ${ExternalAnalysesWorkDir}/${ArgMesh}/${thisCycleDate}/x${meshRatio}.${nCells}.init.${icFileExt} ${icFile}
  #module load nco
  #ncks -A -v qbcphobic,qbcphilic,qbrphobic,qbrphilic,qocphobic,qocphilic,qdust1,qdust2,qdust3,qdust4,qdust5,qni1,qni2,qni3,qso2,qso2v,qso4,qso4v,qseas1,qseas2,qseas3,qseas4,qseas5,qdms,qnh3,qnh4a,qsoapa,qsoapbb,qsoapbg,background_dms,background_h2o2,background_oh,background_no3,background_hno3,background_ptrop,qmsa ${icFile}_tmp ${icFile}
  # Use the workflow-local copy helper from the latest mpas-gocart2g branch.
  set carryFlags = ()
  if ( $?carryLandState ) then
    if ( "$carryLandState" == "True" ) set carryFlags = ($carryFlags --include-land)
  endif
  if ( $?carryHydrometeors ) then
    if ( "$carryHydrometeors" == "True" ) set carryFlags = ($carryFlags --include-hydrometeors)
  endif
  if ( $?carryPersistentHno3 ) then
    if ( "$carryPersistentHno3" == "False" ) set carryFlags = ($carryFlags --reset-hno3)
  endif
  # Non-analysis chemistry, persistent HNO3, land and hydrometeors are not JEDI
  # analysis variables, so in a GOCART2G DA cycle take them from the matching
  # prior forecast (the background the DA started from) rather than from the
  # analysis or recentered IC. The carry switches only decide which of HNO3,
  # land and hydrometeors are carried, not where they come from. The auxiliary
  # file holds GOCART cycling fields, so non-GOCART suites never use it.
  if ( "$PhysicsSuite" == "MPAS-GOCART2G" && "$ArgDACycling" == "True" ) then
    if ( "$ArgEmissionRole" == "ensemble" ) then
      set auxDir = "$prevCyclingEnsFCDirs[$ArgMember]"
    else
      set auxDir = "$prevCyclingFCDirs[$ArgMember]"
    endif
    set carryFlags = ($carryFlags --aux-source "${auxDir}/${FCFilePrefix}.${thisMPASFileDate}.nc")
  endif
  # Run the NetCDF state transfer in its own process/environment. The compiled
  # forecast environment intentionally has no Python netCDF4 package, while
  # environmentNPL.csh supplies the supported NumPy/netCDF4 stack. A child csh
  # prevents the conda modules and libraries from leaking into atmosphere_model.
  # The child cds to mainScriptDir to source the environment, so the IC paths
  # must be absolute (icFile is relative to this forecast's work directory).
  csh -f -c "cd ${mainScriptDir}; source config/environmentNPL.csh; python3 tools/copy_mpas_vars.py $carryFlags ${cwd}/${icFile}_tmp ${cwd}/${icFile}"
  # copy_mpas_vars.py fails fast when a cycling-state variable is missing. tcsh
  # does not abort on a non-zero child, so without this check the guard becomes a
  # silent no-op and the forecast runs from the untouched cold IC, discarding the
  # entire cycled aerosol state while reporting success.
  if ( $status != 0 ) then
    echo "ERROR ${0}: copy_mpas_vars.py failed to transfer GOCART2G cycling state into ${icFile}" > ./FAIL
    exit 1
  endif
endif

  set log = log.${MPASCore}.0000.out
  foreach f ($log $ForecastEXE)
    if ( -e $f ) rm -v $f
  end
  ln -sfv ${ForecastBuildDir}/${ForecastEXE} ./
  echo "{mpiCommand} ${mpiCommand} ./${ForecastEXE}"
  ${mpiCommand} ./${ForecastEXE}


  # Check status
  # ============
  grep "Finished running the ${MPASCore} core" $log
  if ( $status != 0 ) then
    echo "ERROR in $0 : MPAS-Model forecast failed" > ./FAIL
    exit 1
  endif

  ## change invariant fields to a link, keeping for transparency
  rm ${localInvariantFieldsFile}
  mv ${localInvariantFieldsFile}${OrigFileSuffix} ${localInvariantFieldsFile}
endif

if ( "$ArgDeleteZerothForecast" == "True" ) then
  # Optionally remove initial forecast file
  # =======================================
  set fcDate = ${thisValidDate}
  set fcFileDate  = `$TimeFmtChange ${fcDate}`
  set fcFile = ${FCFilePrefix}.${fcFileDate}.00.00.nc
  rm ${fcFile}
  set diagFile = ${DIAGFilePrefix}.${fcFileDate}.00.00.nc
  rm ${diagFile}
endif

date

exit 0
