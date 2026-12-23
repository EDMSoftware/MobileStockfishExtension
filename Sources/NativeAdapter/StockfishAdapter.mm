#include "StockfishAdapter.h"

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <mutex>
#include <sstream>
#include <string>
#include <type_traits>
#include <utility>
#include <vector>

#include "attacks.h"
#include "engine.h"
#include "misc.h"
#include "movegen.h"
#include "position.h"
#include "score.h"
#include "tune.h"
#include "uci.h"

struct MSEngineVariation {
    MSEngineResult result{};
    std::string principalVariation;
    bool exact = false;
};

struct MSEngineHandle {
    explicit MSEngineHandle(std::unique_ptr<Stockfish::Engine> stockfishEngine) :
        engine(std::move(stockfishEngine)) {}

    std::unique_ptr<Stockfish::Engine> engine;
    std::mutex stateMutex;
    std::atomic_bool cancelled{false};
    bool searching = false;
    std::string bestMove;
    size_t expectedVariations = 0;
    std::vector<MSEngineVariation> pendingVariations;
    std::vector<std::vector<MSEngineVariation>> completedVariations;
    std::vector<MSEngineVariation> variations;
    bool receivedBestMove = false;
};

namespace {

std::once_flag stockfishInitialization;

void copy_error(const std::string& message, char *buffer, size_t capacity) {
    if (buffer == nullptr || capacity == 0)
        return;

    const size_t count = std::min(capacity - 1, message.size());
    std::memcpy(buffer, message.data(), count);
    buffer[count] = '\0';
}

std::vector<std::string> split_moves(const std::string& moves) {
    std::istringstream input(moves);
    std::vector<std::string> result;
    std::string move;
    while (input >> move)
        result.push_back(std::move(move));
    return result;
}

int mate_in_moves(int plies) {
    return plies > 0 ? (plies + 1) / 2 : plies / 2;
}

void configure_callbacks(MSEngineHandle *handle) {
    handle->engine->set_on_verify_network([](std::string_view) {});
    handle->engine->set_on_update_full([handle](const Stockfish::Engine::InfoFull& info) {
        if (info.multiPV == 0 || info.multiPV > handle->expectedVariations)
            return;
        if (info.multiPV == 1)
            handle->pendingVariations.clear();
        if (info.multiPV != handle->pendingVariations.size() + 1)
            return;
        MSEngineVariation variation;
        variation.result.depth = info.depth;
        variation.result.nodes = static_cast<uint64_t>(info.nodes);
        variation.principalVariation = info.pv;
        variation.exact = info.bound.empty() && !variation.principalVariation.empty();
        info.score.visit([&variation](const auto& score) {
            using ScoreType = std::decay_t<decltype(score)>;
            if constexpr (std::is_same_v<ScoreType, Stockfish::Score::InternalUnits>) {
                variation.result.evaluationCp = score.value;
                variation.result.hasEvaluationCp = 1;
            } else if constexpr (std::is_same_v<ScoreType, Stockfish::Score::Mate>) {
                variation.result.mateIn = mate_in_moves(score.plies);
                variation.result.hasMateIn = 1;
            } else {
                constexpr int tablebaseCentipawns = 20000;
                variation.result.evaluationCp =
                    (score.win ? tablebaseCentipawns : -tablebaseCentipawns) - score.plies;
                variation.result.hasEvaluationCp = 1;
            }
        });
        handle->pendingVariations.push_back(std::move(variation));
        if (handle->pendingVariations.size() == handle->expectedVariations
            && std::all_of(handle->pendingVariations.begin(), handle->pendingVariations.end(),
                [depth = info.depth](const MSEngineVariation& line) {
                    return line.exact && line.result.depth == depth;
                }))
            handle->completedVariations.push_back(handle->pendingVariations);
    });
    handle->engine->set_on_bestmove([handle](std::string_view bestMove, std::string_view) {
        handle->bestMove.assign(bestMove);
        handle->receivedBestMove = true;
    });
    handle->engine->set_on_start([] {});
    handle->engine->set_on_iter([](const Stockfish::Engine::InfoIter&) {});
    handle->engine->set_on_update_no_moves([](const Stockfish::Engine::InfoShort&) {});

    // Stockfish copies search callbacks into its worker when the thread pool is created.
    handle->engine->resize_threads();
}

}  // namespace

extern "C" MSEngineStatus mse_engine_create(
    const char *network_path,
    MSEngineHandle **engine,
    char *error_message,
    size_t error_capacity
) {
    if (engine == nullptr || network_path == nullptr || network_path[0] == '\0') {
        copy_error("An engine output pointer and NNUE network path are required.", error_message, error_capacity);
        return MSEngineStatusInvalidArgument;
    }

    *engine = nullptr;

    try {
        const std::filesystem::path networkFile(network_path);
        if (!std::filesystem::is_regular_file(networkFile)) {
            copy_error("The bundled Stockfish NNUE network is missing.", error_message, error_capacity);
            return MSEngineStatusNetworkUnavailable;
        }

        std::call_once(stockfishInitialization, [] {
            Stockfish::Attacks::init();
            Stockfish::Position::init();
        });

        auto stockfishEngine = std::make_unique<Stockfish::Engine>();
        std::istringstream networkOption("name EvalFile value " + networkFile.string());
        stockfishEngine->get_options().setoption(networkOption);
        Stockfish::Tune::init(stockfishEngine->get_options());

        std::unique_ptr<MSEngineHandle> createdEngine(new MSEngineHandle(std::move(stockfishEngine)));
        configure_callbacks(createdEngine.get());
        *engine = createdEngine.release();
        return MSEngineStatusSuccess;
    } catch (const std::exception& exception) {
        copy_error(exception.what(), error_message, error_capacity);
        return MSEngineStatusInitializationFailed;
    } catch (...) {
        copy_error("Stockfish initialization failed with an unknown error.", error_message, error_capacity);
        return MSEngineStatusInitializationFailed;
    }
}

extern "C" MSEngineStatus mse_engine_analyze(
    MSEngineHandle *handle,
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
) {
    if (handle == nullptr || fen == nullptr || result == nullptr || depth < 1 || depth > 64
        || best_move == nullptr || best_move_capacity == 0 || principal_variation == nullptr
        || principal_variation_capacity == 0 || multi_pv < 1 || multi_pv > 3 || time_limit_milliseconds < 0
        || time_limit_milliseconds > 120000) {
        copy_error("The engine or analysis parameters are invalid.", error_message, error_capacity);
        return MSEngineStatusInvalidArgument;
    }

    std::memset(result, 0, sizeof(*result));
    best_move[0] = '\0';
    principal_variation[0] = '\0';
    handle->bestMove.clear();
    handle->expectedVariations = 0;
    handle->pendingVariations.clear();
    handle->completedVariations.clear();
    handle->variations.clear();
    handle->receivedBestMove = false;
    try {
        if (const auto positionError = handle->engine->set_position(fen, {})) {
            copy_error(positionError->what(), error_message, error_capacity);
            return MSEngineStatusInvalidFEN;
        }
        Stockfish::Position position;
        Stockfish::StateInfo state{};
        if (const auto positionError = position.set(fen, false, &state)) {
            copy_error(positionError->what(), error_message, error_capacity);
            return MSEngineStatusInvalidFEN;
        }
        handle->expectedVariations = std::min(static_cast<size_t>(multi_pv),
                                             Stockfish::MoveList<Stockfish::LEGAL>(position).size());
        std::istringstream multiPvOption("name MultiPV value " + std::to_string(multi_pv));
        handle->engine->get_options().setoption(multiPvOption);

        Stockfish::Search::LimitsType limits;
        limits.depth = depth;
        limits.startTime = Stockfish::now();
        if (time_limit_milliseconds > 0)
            limits.movetime = time_limit_milliseconds;

        {
            std::lock_guard<std::mutex> lock(handle->stateMutex);
            if (handle->cancelled.load()) {
                handle->searching = false;
                copy_error("Analysis was cancelled before it started.", error_message, error_capacity);
                return MSEngineStatusCancelled;
            }
            handle->searching = true;
            handle->engine->go(limits);
        }

        handle->engine->wait_for_search_finished();

        {
            std::lock_guard<std::mutex> lock(handle->stateMutex);
            handle->searching = false;
        }

        if (handle->cancelled.load()) {
            copy_error("Analysis was cancelled.", error_message, error_capacity);
            return MSEngineStatusCancelled;
        }
        if (!handle->receivedBestMove || handle->bestMove.empty()
            || handle->bestMove == "(none)") {
            copy_error("Stockfish did not return a legal best move for this position.", error_message, error_capacity);
            return MSEngineStatusNoBestMove;
        }

        if (handle->completedVariations.empty()) {
            copy_error("Stockfish did not return a complete ranked analysis.", error_message, error_capacity);
            return MSEngineStatusInternalError;
        }
        // A timed search can report a best move from an unfinished iteration. Use
        // the best move from the latest complete set so every returned rank agrees.
        handle->variations = std::move(handle->completedVariations.back());
        const auto bestMoves = split_moves(handle->variations.front().principalVariation);
        *result = handle->variations.front().result;
        copy_error(bestMoves.front(), best_move, best_move_capacity);
        copy_error(handle->variations.front().principalVariation, principal_variation, principal_variation_capacity);
        return MSEngineStatusSuccess;
    } catch (const std::exception& exception) {
        std::lock_guard<std::mutex> lock(handle->stateMutex);
        handle->searching = false;
        copy_error(exception.what(), error_message, error_capacity);
        return MSEngineStatusInternalError;
    } catch (...) {
        std::lock_guard<std::mutex> lock(handle->stateMutex);
        handle->searching = false;
        copy_error("Stockfish analysis failed with an unknown error.", error_message, error_capacity);
        return MSEngineStatusInternalError;
    }
}

extern "C" int mse_engine_variation_count(const MSEngineHandle *handle) {
    return handle == nullptr ? 0 : static_cast<int>(handle->variations.size());
}

extern "C" MSEngineStatus mse_engine_get_variation(
    const MSEngineHandle *handle, int index, MSEngineResult *result,
    char *principal_variation, size_t principal_variation_capacity
) {
    if (handle == nullptr || index < 0 || static_cast<size_t>(index) >= handle->variations.size()
        || result == nullptr || principal_variation == nullptr || principal_variation_capacity == 0)
        return MSEngineStatusInvalidArgument;
    const auto& variation = handle->variations[static_cast<size_t>(index)];
    if (variation.principalVariation.size() >= principal_variation_capacity)
        return MSEngineStatusInvalidArgument;
    *result = variation.result;
    copy_error(variation.principalVariation, principal_variation, principal_variation_capacity);
    return MSEngineStatusSuccess;
}

extern "C" void mse_engine_stop(MSEngineHandle *handle) {
    if (handle == nullptr)
        return;

    handle->cancelled.store(true);
    std::lock_guard<std::mutex> lock(handle->stateMutex);
    if (handle->searching)
        handle->engine->stop();
}

extern "C" void mse_engine_begin_request(MSEngineHandle *handle) {
    if (handle == nullptr)
        return;

    std::lock_guard<std::mutex> lock(handle->stateMutex);
    handle->cancelled.store(false);
}

extern "C" void mse_engine_destroy(MSEngineHandle *handle) {
    if (handle == nullptr)
        return;

    mse_engine_stop(handle);
    handle->engine->wait_for_search_finished();
    delete handle;
}
