#ifndef STOCKFISH_ADAPTER_H
#define STOCKFISH_ADAPTER_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct MSEngineHandle MSEngineHandle;

typedef enum MSEngineStatus {
    MSEngineStatusSuccess = 0,
    MSEngineStatusInvalidArgument = 1,
    MSEngineStatusInvalidFEN = 2,
    MSEngineStatusInitializationFailed = 3,
    MSEngineStatusNetworkUnavailable = 4,
    MSEngineStatusCancelled = 5,
    MSEngineStatusNoBestMove = 6,
    MSEngineStatusInternalError = 7
} MSEngineStatus;

typedef struct MSEngineResult {
    int evaluationCp;
    int hasEvaluationCp;
    int mateIn;
    int hasMateIn;
    int depth;
    uint64_t nodes;
} MSEngineResult;

MSEngineStatus mse_engine_create(
    const char *network_path,
    MSEngineHandle **engine,
    char *error_message,
    size_t error_capacity
);

MSEngineStatus mse_engine_analyze(
    MSEngineHandle *engine,
    const char *fen,
    int depth,
    int multi_pv,
    int time_limit_milliseconds,
    MSEngineResult *result,
    char *best_move,
    size_t best_move_capacity,
    char *principal_variation,
    size_t principal_variation_capacity,
    char *error_message,
    size_t error_capacity
);

int mse_engine_variation_count(const MSEngineHandle *engine);
MSEngineStatus mse_engine_get_variation(
    const MSEngineHandle *engine,
    int index,
    MSEngineResult *result,
    char *principal_variation,
    size_t principal_variation_capacity
);

void mse_engine_begin_request(MSEngineHandle *engine);
void mse_engine_stop(MSEngineHandle *engine);
void mse_engine_destroy(MSEngineHandle *engine);

#ifdef __cplusplus
}
#endif

#endif
