using HasiShot.Core;
using Xunit;

public class StartCommandTests
{
    [Theory]
    [InlineData("--region", StartCommand.Region)]
    [InlineData("/Region", StartCommand.Region)]
    [InlineData("bereich", StartCommand.Region)]
    [InlineData("--fullscreen", StartCommand.FullScreen)]
    [InlineData("--reopen", StartCommand.Reopen)]
    [InlineData("--record", StartCommand.Record)]
    [InlineData("--settings", StartCommand.Settings)]
    [InlineData("--click", StartCommand.Click)]
    public void ParsesArguments(string arg, StartCommand expected) =>
        Assert.Equal(expected, StartCommands.Parse(new[] { arg }));

    [Fact]
    public void UnknownOrEmptyMeansNone()
    {
        Assert.Equal(StartCommand.None, StartCommands.Parse(Array.Empty<string>()));
        Assert.Equal(StartCommand.None, StartCommands.Parse(new[] { "--record-test", "out.mp4" }));
        Assert.Equal(StartCommand.FullScreen, StartCommands.Parse(new[] { "--foo", "--fullscreen", "--region" }));
    }

    [Theory]
    [InlineData(StartCommand.Region)]
    [InlineData(StartCommand.FullScreen)]
    [InlineData(StartCommand.Reopen)]
    [InlineData(StartCommand.Record)]
    [InlineData(StartCommand.Settings)]
    [InlineData(StartCommand.Click)]
    public void ArgumentRoundTrips(StartCommand command) =>
        Assert.Equal(command, StartCommands.Parse(new[] { StartCommands.Argument(command) }));

    [Fact]
    public void SecondInstanceWithoutArgumentIsAClick()
    {
        Assert.Equal(StartCommand.Click, StartCommands.ForSecondInstance(StartCommand.None));
        Assert.Equal(StartCommand.Settings, StartCommands.ForSecondInstance(StartCommand.Settings));
    }

    [Fact]
    public void ClickCountsOnlyAfterGracePeriod()
    {
        Assert.Equal(StartCommand.None, StartCommands.Resolve(StartCommand.Click, TimeSpan.FromSeconds(3)));
        Assert.Equal(StartCommand.Region, StartCommands.Resolve(StartCommand.Click, TimeSpan.FromMinutes(5)));
        Assert.Equal(StartCommand.Record, StartCommands.Resolve(StartCommand.Record, TimeSpan.Zero));
    }
}
