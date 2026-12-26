using System;
using System.Collections.Generic;
using System.Drawing;
using System.Windows;
using WF = System.Windows.Forms;

namespace HasiShot.App;

public sealed class TrayIcon : IDisposable
{
    private readonly WF.NotifyIcon _icon;
    private readonly WF.ToolStripMenuItem _reopenItem;

    private readonly WF.ToolStripMenuItem _captureItem;

    public sealed record Actions(Action Capture, Action FullScreen, Action Reopen, Action OpenFolder, Action Settings, Action About, Action ToggleRecording, Action Guide, Action PinHelp, Action Quit,
        Action<int> DelayedCapture, Action CancelDelay, Action<int> OpenHistory);

    /// <summary>Eintrag im Verlauf-Menü.</summary>
    public sealed record HistoryEntry(string Title, Image? Thumbnail);

    private readonly WF.ToolStripMenuItem _historyItem = new("Letzte Screenshots") { Enabled = false };
    private readonly Actions _actions;
    private bool _countingDown;
    private readonly WF.ToolStripMenuItem _fullScreenItem;
    private readonly WF.ToolStripMenuItem _recordItem;
    private readonly Icon _normalIcon;
    private Icon? _recordingIcon;
    private bool _recording;
    private string _recordLabel = "Strg+F2";

    public TrayIcon(string shortcutLabel, Actions actions)
    {
        var menu = new WF.ContextMenuStrip();
        _captureItem = new WF.ToolStripMenuItem($"Bereich aufnehmen   {shortcutLabel}", null, (_, _) => actions.Capture());
        menu.Items.Add(_captureItem);
        _fullScreenItem = new WF.ToolStripMenuItem("Ganzen Bildschirm aufnehmen   Shift+F2", null, (_, _) => actions.FullScreen());
        menu.Items.Add(_fullScreenItem);
        _recordItem = new WF.ToolStripMenuItem("Bildschirmaufnahme starten (MP4)   Strg+F2", null, (_, _) => actions.ToggleRecording());
        menu.Items.Add(_recordItem);
        _actions = actions;
        var delayItem = new WF.ToolStripMenuItem("Mit Verzögerung aufnehmen") { ToolTipText = "Zeit, um ein Menü oder einen Tooltip zu öffnen – dann wie gewohnt auswählen" };
        foreach (var seconds in new[] { 3, 5, 10 })
            delayItem.DropDownItems.Add($"{seconds} Sekunden", null, (_, _) => actions.DelayedCapture(seconds));
        menu.Items.Add(delayItem);
        _reopenItem = new WF.ToolStripMenuItem("Letzten Screenshot bearbeiten", null, (_, _) => actions.Reopen()) { Enabled = false };
        menu.Items.Add(_reopenItem);
        menu.Items.Add(_historyItem);
        menu.Items.Add("Anleitung erstellen (PDF)…", null, (_, _) => actions.Guide());
        menu.Items.Add(new WF.ToolStripSeparator());
        menu.Items.Add("HasiShot-Ordner öffnen", null, (_, _) => actions.OpenFolder());
        menu.Items.Add("Einstellungen…", null, (_, _) => actions.Settings());
        menu.Items.Add("An Taskleiste anheften – so geht's…", null, (_, _) => actions.PinHelp());
        menu.Items.Add("Über HasiShot…", null, (_, _) => actions.About());
        menu.Items.Add(new WF.ToolStripSeparator());
        menu.Items.Add("HasiShot beenden", null, (_, _) => actions.Quit());
        _normalIcon = LoadIcon();
        _icon = new WF.NotifyIcon
        {
            Icon = _normalIcon,
            Text = "HasiShot – Klick: Bereich, Shift-Klick: Bildschirm",
            Visible = true,
            ContextMenuStrip = menu,
        };
        _icon.MouseClick += (_, e) =>
        {
            if (e.Button != WF.MouseButtons.Left) return;
            if (_countingDown) { actions.CancelDelay(); return; }
            if (_recording) { actions.ToggleRecording(); return; }
            if ((WF.Control.ModifierKeys & WF.Keys.Shift) == WF.Keys.Shift) actions.FullScreen(); else actions.Capture();
        };
    }

    public void SetShortcutLabel(string label) => _captureItem.Text = $"Bereich aufnehmen   {label}";
    public void SetFullScreenLabel(string label) => _fullScreenItem.Text = $"Ganzen Bildschirm aufnehmen   {label}";
    public void SetRecordLabel(string label) { _recordLabel = label; if (!_recording) _recordItem.Text = $"Bildschirmaufnahme starten (MP4)   {label}"; }

    /// <summary>Rotes Icon mit laufender Zeit während der Aufnahme.</summary>
    public void SetRecording(bool recording, TimeSpan elapsed = default)
    {
        _recording = recording;
        if (recording)
        {
            _recordingIcon ??= MakeRecordingIcon();
            _icon.Icon = _recordingIcon;
            _icon.Text = $"Aufnahme läuft {elapsed:m\\:ss} – Klick zum Stoppen";
            _recordItem.Text = "Aufnahme stoppen";
        }
        else
        {
            _icon.Icon = _normalIcon;
            _icon.Text = "HasiShot – Klick: Bereich, Shift-Klick: Bildschirm";
            _recordItem.Text = $"Bildschirmaufnahme starten (MP4)   {_recordLabel}";
        }
    }

    private static Icon MakeRecordingIcon()
    {
        using var bmp = new Bitmap(32, 32);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            g.Clear(Color.Transparent);
            g.FillEllipse(Brushes.Red, 4, 4, 24, 24);
            g.FillEllipse(Brushes.White, 11, 11, 10, 10);
        }
        return Icon.FromHandle(bmp.GetHicon());
    }

    private static Icon LoadIcon()
    {
        var resource = Application.GetResourceStream(new Uri("pack://application:,,,/Assets/hasishot.ico"));
        return resource != null ? new Icon(resource.Stream) : SystemIcons.Application;
    }

    public void SetReopenEnabled(bool enabled) => _reopenItem.Enabled = enabled;

    /// <summary>Verlauf-Menü neu aufbauen (neueste zuerst).</summary>
    public void SetHistory(IReadOnlyList<HistoryEntry> entries)
    {
        foreach (WF.ToolStripItem old in _historyItem.DropDownItems) old.Image?.Dispose();
        _historyItem.DropDownItems.Clear();
        for (int i = 0; i < entries.Count; i++)
        {
            int index = i;
            var item = new WF.ToolStripMenuItem(entries[i].Title, entries[i].Thumbnail, (_, _) => _actions.OpenHistory(index));
            _historyItem.DropDownItems.Add(item);
        }
        if (entries.Count > 0)
        {
            _historyItem.DropDownItems.Add(new WF.ToolStripSeparator());
            _historyItem.DropDownItems.Add(new WF.ToolStripMenuItem("Seit Programmstart, höchstens 10") { Enabled = false });
        }
        _historyItem.DropDown.ImageScalingSize = new System.Drawing.Size(48, 32);
        _historyItem.Enabled = entries.Count > 0;
    }

    /// <summary>Countdown der verzögerten Aufnahme im Tooltip; null = vorbei. Klick aufs Symbol bricht ab.</summary>
    public void SetCountdown(int? seconds)
    {
        _countingDown = seconds != null;
        if (_recording) return;
        _icon.Text = seconds is { } s ? $"Aufnahme in {s} s – Klick bricht ab" : "HasiShot – Klick: Bereich, Shift-Klick: Bildschirm";
    }

    /// <summary>Kurzer Hinweis als Benachrichtigung (Windows zeigt ihn über dem Infobereich).</summary>
    public void ShowHint(string title, string text)
    {
        try { _icon.ShowBalloonTip(10000, title, text, WF.ToolTipIcon.Info); } catch { /* optional */ }
    }

    public void Dispose()
    {
        _icon.Visible = false;
        _icon.Dispose();
    }
}
