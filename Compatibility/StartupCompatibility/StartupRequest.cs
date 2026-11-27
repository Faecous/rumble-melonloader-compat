using System.Collections;

namespace RumbleStartupCompatibility;

internal static class StartupRequest
{
    // The verified coroutine yields exactly one WaitForSeconds before its Gym request.
    internal static IEnumerator WaitForInput(IEnumerator original, Func<bool> sameLoader,
        Func<bool> ready, Action onHeld, Action onReleased)
    {
        try
        {
            if (!original.MoveNext())
                yield break;
            yield return original.Current;

            var held = false;
            while (sameLoader())
            {
                if (ready())
                {
                    if (held)
                        onReleased();
                    while (original.MoveNext())
                        yield return original.Current;
                    yield break;
                }
                if (!held)
                {
                    onHeld();
                    held = true;
                }
                yield return null;
            }
        }
        finally
        {
            (original as IDisposable)?.Dispose();
        }
    }
}
