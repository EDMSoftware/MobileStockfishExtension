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

    public async Task<StockfishResult> AnalyzeAsync(string fen, int depth, int timeLimitMilliseconds = 5000,
        int multiPv = 1)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(fen);
        if (depth is < 1 or > 64)
            throw new ArgumentOutOfRangeException(nameof(depth));
        if (timeLimitMilliseconds is < 1 or > 120000)
            throw new ArgumentOutOfRangeException(nameof(timeLimitMilliseconds));
        if (multiPv is < 1 or > 3)
            throw new ArgumentOutOfRangeException(nameof(multiPv));
        if (!OperatingSystem.IsIOSVersionAtLeast(26))
            throw new PlatformNotSupportedException("Stockfish analysis requires iOS 26 or later.");

        var id = Guid.NewGuid().ToString();
        var request = new AnalysisRequest(1, id, fen, depth, multiPv, timeLimitMilliseconds);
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

        if (response.Variations is null && multiPv == 1)
        {
            var line = new StockfishVariation(response.EvaluationCp, response.MateIn, response.Depth.Value,
                response.Nodes.Value, response.PrincipalVariation);
            return new StockfishResult(response.BestMove, response.EvaluationCp, response.MateIn,
                response.Depth.Value, response.Nodes.Value, response.PrincipalVariation, [line]);
        }
        if (response.Variations is null || response.Variations.Length is 0
            || response.Variations.Length > multiPv
            || response.Variations.Any(line => line.PrincipalVariation is null || line.PrincipalVariation.Length == 0
                || string.IsNullOrWhiteSpace(line.PrincipalVariation[0]) || line.Depth is null || line.Nodes is null
                || (line.EvaluationCp is null) == (line.MateIn is null))
            || response.Variations[0].PrincipalVariation![0] != response.BestMove
            || response.Variations[0].EvaluationCp != response.EvaluationCp
            || response.Variations[0].MateIn != response.MateIn
            || response.Variations[0].Depth != response.Depth
            || response.Variations[0].Nodes != response.Nodes
            || !response.Variations[0].PrincipalVariation!.SequenceEqual(response.PrincipalVariation))
            throw new InvalidOperationException("The Stockfish extension returned incomplete ranked variations.");

        var variations = response.Variations.Select(line => new StockfishVariation(line.EvaluationCp, line.MateIn,
            line.Depth!.Value, line.Nodes!.Value, line.PrincipalVariation!)).ToArray();
        return new StockfishResult(response.BestMove, response.EvaluationCp, response.MateIn,
            response.Depth.Value, response.Nodes.Value, response.PrincipalVariation, variations);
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
    string BestMove, int? EvaluationCp, int? MateIn, int Depth, ulong Nodes, IReadOnlyList<string> PrincipalVariation,
    IReadOnlyList<StockfishVariation> Variations);

public sealed record StockfishVariation(
    int? EvaluationCp, int? MateIn, int Depth, ulong Nodes, IReadOnlyList<string> PrincipalVariation);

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
    [property: JsonPropertyName("variations")] AnalysisVariation[]? Variations,
    [property: JsonPropertyName("errorCode")] string? ErrorCode,
    [property: JsonPropertyName("errorMessage")] string? ErrorMessage);

internal sealed record AnalysisVariation(
    [property: JsonPropertyName("evaluationCp")] int? EvaluationCp,
    [property: JsonPropertyName("mateIn")] int? MateIn,
    [property: JsonPropertyName("depth")] int? Depth,
    [property: JsonPropertyName("nodes")] ulong? Nodes,
    [property: JsonPropertyName("principalVariation")] string[]? PrincipalVariation);

[JsonSerializable(typeof(AnalysisRequest))]
[JsonSerializable(typeof(AnalysisResponse))]
internal sealed partial class AnalysisJsonContext : JsonSerializerContext;
