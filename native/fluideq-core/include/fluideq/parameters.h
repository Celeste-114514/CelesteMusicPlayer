#pragma once
// Local sparse table for the two legacy controls exercised by engine_test.
// Audio settings are passed through FeqChainSettings, independent of this table.
#define FEQ_CORE_VERSION "celeste-stage1"
#define FEQ_PARAMETER_COUNT 2
#define FEQ_PARAM_MASTER_OUTPUT_TRIM_DB 1
#define FEQ_PARAM_EQ_BANDS_GAIN_DB 2
inline int feq_parameter_slot(unsigned id) { return id == 1 ? 0 : id == 2 ? 1 : -1; }
