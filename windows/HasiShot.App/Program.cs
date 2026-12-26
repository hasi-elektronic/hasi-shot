using System;
using System.Threading;
using System.Windows;
using HasiShot.Core;

namespace HasiShot.App;

public static class Program
{
    [STAThread]
    public static void Main(string[] args)
    {
        var command = StartCommands.Parse(args);
        Taskbar.SetAppId();
        using var mutex = new Mutex(true, "HasiShot.SingleInstance", out var createdNew);
        if (!createdNew)
        {
            // Läuft schon: Auftrag weiterreichen (Klick auf das Taskleisten-Symbol, Jump List) und gehen.
            SingleInstance.Send(StartCommands.ForSecondInstance(command));
            return;
        }
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        var controller = new AppController();
        using var listening = new CancellationTokenSource();
        app.Startup += (_, _) =>
        {
            controller.Start();
            SingleInstance.Listen(cmd => app.Dispatcher.BeginInvoke(() => controller.Run(cmd)), listening.Token);
            if (command != StartCommand.None)
                app.Dispatcher.BeginInvoke(() => controller.Run(command), System.Windows.Threading.DispatcherPriority.Background);
        };
        app.Exit += (_, _) => { listening.Cancel(); controller.Dispose(); };
        app.Run();
    }
}
