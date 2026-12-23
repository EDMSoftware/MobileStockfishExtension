using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Serialization;
using Foundation;
using ObjCRuntime;

namespace MobileStockfish;

public sealed class StockfishClient
{
    private static readonly NativeCallback Callback = OnCompleted;
    private static readonly Lazy<NativeAnalyze> Analyze = new(() =>
    {
        var path = Path.Combine(NSBundle.MainBundle.BundlePath, "Frameworks", "MobileStockfishHost.framework", "MobileStockfishHost");
        var library = NativeLibrary.Load(path);
        return Marshal.GetDelegateForFunctionPointer<NativeAnalyze>(NativeLibrary.GetExport(library, "mse_host_analyze"));
    });

    public async Task<StockfishResult> AnalyzeAsync(string fen, int depth, int timeLimitMilliseconds = 5000)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(fen);
        if (depth is < 1 or > 64)
            throw new ArgumentOutOfRangeException(nameof(depth));
        if (timeLimitMilliseconds is < 1 or > 120000)
            throw new ArgumentOutOfRangeException(nameof(timeLimitMilliseconds));
        if (!OperatingSystem.IsIOSVersionAtLeast(26))
            throw new PlatformNotSupportedException("Stockfish analysis requires iOS 26 or later.");

        var id = Guid.NewGuid().ToString();
        var request = new AnalysisRequest(1, id, fen, depth, 1, timeLimitMilliseconds);
        var json = JsonSerializer.Serialize(request, AnalysisJsonContext.Default.AnalysisRequest);
        var completion = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
        var handle = GCHandle.Alloc(completion);
        try
        {
            Analyze.Value(json, Callback, GCHandle.ToIntPtr(handle));
        }
        catch (DllNotFoundException exception)
        {
            handle.Free();
            throw new PlatformNotSupportedException("The Stockfish host bridge is not included in this app build.", exception);
        }
        catch
        {
            handle.Free();
            throw;
        }

        var responseJson = await completion.Task.ConfigureAwait(false);
        var response = JsonSerializer.Deserialize(responseJson, AnalysisJsonContext.Default.AnalysisResponse)
            ?? throw new InvalidOperationException("The Stockfish extension returned an empty response.");
        if (response.Version != 1 || response.RequestId != id || response.Success is null)
            throw new InvalidOperationException("The Stockfish extension returned an incompatible response.");
        if (response.Success == false)
            throw new StockfishException(response.ErrorCode, response.ErrorMessage);
        if (string.IsNullOrWhiteSpace(response.BestMove) || response.Depth is null || response.Nodes is null ||
            response.PrincipalVariation is null || response.EvaluationPerspective != "sideToMove" ||
            (response.EvaluationCp is null) == (response.MateIn is null))
            throw new InvalidOperationException("The Stockfish extension returned an incomplete analysis.");

        return new StockfishResult(response.BestMove, response.EvaluationCp, response.MateIn,
            response.Depth.Value, response.Nodes.Value, response.PrincipalVariation);
    }

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate void NativeCallback(IntPtr response, IntPtr error, IntPtr context);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate void NativeAnalyze([MarshalAs(UnmanagedType.LPUTF8Str)] string request, NativeCallback callback, IntPtr context);

    [MonoPInvokeCallback(typeof(NativeCallback))]
    private static void OnCompleted(IntPtr response, IntPtr error, IntPtr context)
    {
        var handle = GCHandle.FromIntPtr(context);
        var completion = (TaskCompletionSource<string>)handle.Target!;
        handle.Free();
        if (error != IntPtr.Zero)
            completion.TrySetException(new InvalidOperationException(Marshal.PtrToStringUTF8(error)));
        else if (response == IntPtr.Zero)
            completion.TrySetException(new InvalidOperationException("The Stockfish extension returned no response."));
        else
            completion.TrySetResult(Marshal.PtrToStringUTF8(response)!);
    }
}

public sealed record StockfishResult(
    string BestMove, int? EvaluationCp, int? MateIn, int Depth, ulong Nodes, IReadOnlyList<string> PrincipalVariation);

public sealed class StockfishException(string? code, string? message)
    : Exception(message ?? $"Stockfish analysis failed ({code ?? "unknown error"}).")
{
    public string? Code { get; } = code;
}

internal sealed record AnalysisRequest(
    [property: JsonPropertyName("version")] int Version,
    [property: JsonPropertyName("requestID")] string RequestId,
    [property: JsonPropertyName("fen")] string Fen,
    [property: JsonPropertyName("depth")] int Depth,
    [property: JsonPropertyName("multiPV")] int MultiPv,
    [property: JsonPropertyName("timeLimitMilliseconds")] int TimeLimitMilliseconds);

internal sealed record AnalysisResponse(
    [property: JsonPropertyName("version")] int? Version,
    [property: JsonPropertyName("requestID")] string? RequestId,
    [property: JsonPropertyName("success")] bool? Success,
    [property: JsonPropertyName("bestMove")] string? BestMove,
    [property: JsonPropertyName("evaluationCp")] int? EvaluationCp,
    [property: JsonPropertyName("mateIn")] int? MateIn,
    [property: JsonPropertyName("evaluationPerspective")] string? EvaluationPerspective,
    [property: JsonPropertyName("depth")] int? Depth,
    [property: JsonPropertyName("nodes")] ulong? Nodes,
    [property: JsonPropertyName("principalVariation")] string[]? PrincipalVariation,
    [property: JsonPropertyName("errorCode")] string? ErrorCode,
    [property: JsonPropertyName("errorMessage")] string? ErrorMessage);

[JsonSerializable(typeof(AnalysisRequest))]
[JsonSerializable(typeof(AnalysisResponse))]
internal sealed partial class AnalysisJsonContext : JsonSerializerContext;
