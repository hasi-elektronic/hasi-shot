using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Shell;
using HasiShot.Core;

namespace HasiShot.App;

/// <summary>
/// HasiShot als Symbol in der Taskleiste: eine feste App-ID, damit Start-Menü-Verknüpfung, angeheftetes
/// Symbol und offene Fenster zusammengehören, plus eine Jump List (Rechtsklick auf das Symbol).
/// Anheften selbst kann nur der Benutzer — Windows erlaubt das Programmen nicht.
/// </summary>
public static class Taskbar
{
    /// <summary>Muss mit <c>AppUserModelID</c> in windows/installer/HasiShot.iss übereinstimmen.</summary>
    public const string AppUserModelId = "HasiElektronic.HasiShot";

    [DllImport("shell32.dll", SetLastError = true)]
    private static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string appId);

    /// <summary>Vor dem ersten Fenster aufrufen.</summary>
    public static void SetAppId()
    {
        try { SetCurrentProcessExplicitAppUserModelID(AppUserModelId); } catch { /* optional */ }
    }

    /// <summary>Jump List mit den wichtigsten Aufgaben setzen. Jeder Eintrag startet HasiShot.exe mit einem Argument.</summary>
    public static void ApplyJumpList(Settings settings)
    {
        try
        {
            var exe = Environment.ProcessPath;
            if (string.IsNullOrEmpty(exe)) return;
            var list = new JumpList { ShowFrequentCategory = false, ShowRecentCategory = false };

            void Add(string title, StartCommand command, string description) =>
                list.JumpItems.Add(new JumpTask
                {
                    Title = title,
                    Description = description,
                    ApplicationPath = exe,
                    Arguments = StartCommands.Argument(command),
                    IconResourcePath = exe,
                    IconResourceIndex = 0,
                });

            Add(WithKey("Bereich aufnehmen", settings.HotkeyRegion?.Label), StartCommand.Region, "Einen Bildschirmausschnitt auswählen und bearbeiten");
            Add(WithKey("Ganzen Bildschirm aufnehmen", settings.HotkeyFullScreen?.Label), StartCommand.FullScreen, "Den Bildschirm unter der Maus aufnehmen");
            Add(WithKey("Bildschirmaufnahme starten/stoppen", settings.HotkeyRecord?.Label), StartCommand.Record, "Bereich als MP4 aufnehmen, max. 3 Minuten");
            Add("Letzten Screenshot bearbeiten", StartCommand.Reopen, "Den zuletzt aufgenommenen Screenshot wieder öffnen");
            Add("Einstellungen…", StartCommand.Settings, "Tastenkürzel, Speicherordner, Wasserzeichen, Stempel");

            JumpList.SetJumpList(Application.Current, list);
        }
        catch
        {
            // Jump List ist Komfort, kein Muss.
        }
    }

    private static string WithKey(string title, string? key) => string.IsNullOrEmpty(key) ? title : $"{title}   {key}";

    public const string PinHelp =
        "So kommt HasiShot fest in die Taskleiste:\n\n" +
        "1. Start-Menü öffnen und „HasiShot“ eintippen\n" +
        "2. Rechtsklick auf HasiShot → „An Taskleiste anheften“\n\n" +
        "Oder: Solange ein HasiShot-Fenster offen ist, dessen Symbol in der Taskleiste rechtsklicken → „An Taskleiste anheften“.\n\n" +
        "Danach: Klick auf das Symbol = Bereich aufnehmen. Rechtsklick = Ganzer Bildschirm, Bildschirmaufnahme, letzter Screenshot, Einstellungen.\n\n" +
        "Tipp: Das kleine Symbol im Infobereich (rechts unten) lässt sich mit der Maus neben die Uhr ziehen, dann ist es immer sichtbar.";

    public const string FirstRunHint =
        "HasiShot läuft im Infobereich (rechts unten, evtl. hinter dem Pfeil ^). " +
        "Für ein festes Symbol in der Taskleiste: HasiShot im Start-Menü rechtsklicken → „An Taskleiste anheften“.";
}
