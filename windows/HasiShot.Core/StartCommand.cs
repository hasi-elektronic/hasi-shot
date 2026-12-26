namespace HasiShot.Core;

/// <summary>
/// Was HasiShot beim Start tun soll. Kommt von der Kommandozeile (Jump List, Start-Menü,
/// Desktop-Verknüpfung) oder von einer zweiten Instanz, die ihren Auftrag an die laufende weiterreicht.
/// </summary>
public enum StartCommand
{
    /// <summary>Nur still im Infobereich starten (Autostart, erster Start nach der Installation).</summary>
    None,
    /// <summary>Zweiter Start ohne Argument: der Benutzer hat das Symbol in der Taskleiste angeklickt.</summary>
    Click,
    Region,
    FullScreen,
    Reopen,
    Record,
    Settings,
}

public static class StartCommands
{
    /// <summary>Named Pipe, über die eine zweite Instanz ihren Befehl an die laufende schickt.</summary>
    public const string PipeName = "HasiShot.Commands";

    /// <summary>
    /// Kommandozeile → Befehl. Groß/klein, Bindestriche und Schrägstrich sind egal („--region“, „/Region“, „bereich“).
    /// Unbekannte Argumente werden ignoriert; das erste erkannte zählt.
    /// </summary>
    public static StartCommand Parse(IEnumerable<string> args)
    {
        foreach (var arg in args)
        {
            switch (arg.Trim().TrimStart('-', '/').ToLowerInvariant())
            {
                case "click": return StartCommand.Click;
                case "region": case "bereich": return StartCommand.Region;
                case "fullscreen": case "bildschirm": return StartCommand.FullScreen;
                case "reopen": case "letzter": return StartCommand.Reopen;
                case "record": case "aufnahme": return StartCommand.Record;
                case "settings": case "einstellungen": return StartCommand.Settings;
            }
        }
        return StartCommand.None;
    }

    /// <summary>Befehl → Kommandozeilen-Argument (für Jump List und Pipe). <see cref="StartCommand.None"/> → leer.</summary>
    public static string Argument(StartCommand command) => command switch
    {
        StartCommand.Click => "--click",
        StartCommand.Region => "--region",
        StartCommand.FullScreen => "--fullscreen",
        StartCommand.Reopen => "--reopen",
        StartCommand.Record => "--record",
        StartCommand.Settings => "--settings",
        _ => "",
    };

    /// <summary>
    /// Was eine zweite Instanz an die laufende schickt: ihr Argument — oder <see cref="StartCommand.Click"/>,
    /// wenn sie ohne Argument gestartet wurde (Klick auf das angeheftete Symbol, Doppelklick auf die EXE).
    /// </summary>
    public static StartCommand ForSecondInstance(StartCommand parsed) =>
        parsed == StartCommand.None ? StartCommand.Click : parsed;

    /// <summary>
    /// Ein Klick ohne Argument gilt nur als Aufnahmewunsch, wenn die Instanz schon eine Weile läuft.
    /// Kurz nach dem Anmelden kann der zweite Start auch ein doppelter Autostart sein (Setup-Verknüpfung
    /// plus Registry) — der darf kein Auswahlfenster öffnen.
    /// </summary>
    public static readonly TimeSpan ClickGracePeriod = TimeSpan.FromSeconds(30);

    public static StartCommand Resolve(StartCommand command, TimeSpan uptime) =>
        command == StartCommand.Click ? (uptime >= ClickGracePeriod ? StartCommand.Region : StartCommand.None) : command;
}
