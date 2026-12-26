using System;
using System.IO;
using System.IO.Pipes;
using System.Threading;
using System.Threading.Tasks;
using HasiShot.Core;

namespace HasiShot.App;

/// <summary>
/// HasiShot läuft nur einmal. Startet der Benutzer es trotzdem erneut — Klick auf das angeheftete
/// Taskleisten-Symbol, Jump List, Start-Menü — reicht die zweite Instanz ihren Befehl per Named Pipe
/// an die laufende weiter und beendet sich.
/// </summary>
public static class SingleInstance
{
    /// <summary>Befehl an die laufende Instanz schicken. false, wenn keine erreichbar ist (z. B. ältere Version).</summary>
    public static bool Send(StartCommand command)
    {
        try
        {
            using var client = new NamedPipeClientStream(".", StartCommands.PipeName, PipeDirection.Out);
            client.Connect(2000);
            using var writer = new StreamWriter(client) { AutoFlush = true };
            writer.WriteLine(StartCommands.Argument(command));
            return true;
        }
        catch
        {
            return false;
        }
    }

    /// <summary>Im Hintergrund auf Befehle warten. <paramref name="handler"/> läuft auf einem Thread-Pool-Thread.</summary>
    public static void Listen(Action<StartCommand> handler, CancellationToken token)
    {
        _ = Task.Run(async () =>
        {
            while (!token.IsCancellationRequested)
            {
                try
                {
                    using var server = new NamedPipeServerStream(StartCommands.PipeName, PipeDirection.In, 1,
                        PipeTransmissionMode.Byte, PipeOptions.Asynchronous);
                    await server.WaitForConnectionAsync(token);
                    using var reader = new StreamReader(server);
                    var line = await reader.ReadLineAsync(token);
                    if (line != null) handler(StartCommands.Parse(new[] { line }));
                }
                catch (OperationCanceledException)
                {
                    return;
                }
                catch
                {
                    // Pipe belegt oder Lesefehler: kurz warten, dann neu aufmachen.
                    try { await Task.Delay(500, token); } catch (OperationCanceledException) { return; }
                }
            }
        }, token);
    }
}
