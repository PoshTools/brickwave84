using GetBricked.Core;
using NUnit.Framework;

public sealed class BreakoutLaunchOptionsTests
{
    [Test]
    public void HasSwitch_FindsAutopilotIgnoringCase()
    {
        var args = new[] { "Brickwave84.exe", "-screen-width", "1920", "-AutoPilot" };

        Assert.That(BreakoutLaunchOptions.HasSwitch(args, BreakoutLaunchOptions.AutopilotSwitch), Is.True);
    }

    [Test]
    public void HasSwitch_IsFalseWhenSwitchMissingOrOnlyAValue()
    {
        Assert.That(BreakoutLaunchOptions.HasSwitch(new[] { "Brickwave84.exe", "-popupwindow" }, BreakoutLaunchOptions.AutopilotSwitch), Is.False);
        Assert.That(BreakoutLaunchOptions.HasSwitch(new[] { "Brickwave84.exe", "-logFile", "autopilot" }, BreakoutLaunchOptions.AutopilotSwitch), Is.False);
        Assert.That(BreakoutLaunchOptions.HasSwitch(null, BreakoutLaunchOptions.AutopilotSwitch), Is.False);
    }
}
