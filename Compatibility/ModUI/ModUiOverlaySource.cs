using UnityEngine;
using UnityEngine.UI;
using UnityEngine.EventSystems;
using UnityEngine.InputSystem.UI;

internal static class ModUiOverlaySource
{
    private static GameObject overlay;
    private static GameObject window;
    private static GameObject menuInput;

    // Called only for the original UI.InitUI scene lookup, before its windows are constructed.
    public static GameObject ResolveParent(string legacyPath)
    {
        var existing = GameObject.Find(legacyPath);
        if (existing) return existing;
        var game = GameObject.Find("Game Instance");
        if (!game) return existing;
        var legacy = game.transform.Find("UI");
        if (!legacy || legacy.gameObject.activeInHierarchy) return existing;
        var canvasTemplate = legacy.GetComponent<Canvas>();
        if (!canvasTemplate || canvasTemplate.renderMode != RenderMode.ScreenSpaceOverlay) return existing;

        var prior = game.transform.Find("RumbleModUI Screen Overlay");
        if (prior && prior.GetComponent<Canvas>() && prior.GetComponent<GraphicRaycaster>()) { overlay = prior.gameObject; return overlay; }
        var host = new GameObject("RumbleModUI Screen Overlay");
        host.SetActive(false);
        host.transform.SetParent(game.transform, false);
        var canvas = host.AddComponent<Canvas>();
        canvas.renderMode = RenderMode.ScreenSpaceOverlay;
        canvas.sortingOrder = canvasTemplate.sortingOrder;
        host.AddComponent<GraphicRaycaster>();
        host.SetActive(true);
        overlay = host;
        return host;
    }
    // The inactive original canvas also owns the original EventSystem. Only service this menu.
    public static void SyncInput()
    {
        if (!overlay) return;
        if (!window)
        {
            var child = overlay.transform.Find("Mod_Setting_UI");
            if (!child) return;
            window = child.gameObject;
        }
        if (!window.activeInHierarchy)
        {
            if (menuInput && menuInput.activeSelf) menuInput.SetActive(false);
            return;
        }
        if (menuInput && menuInput.activeSelf)
        {
            // Another system appeared after the menu opened. Disabling ours lets Unity promote it.
            if (EventSystem.m_EventSystems.Count > 1) menuInput.SetActive(false);
            return;
        }
        if (EventSystem.current) return;
        if (!menuInput)
        {
            menuInput = new GameObject("RumbleModUI Menu Input");
            menuInput.SetActive(false);
            menuInput.transform.SetParent(overlay.transform, false);
            menuInput.AddComponent<EventSystem>();
            // The stock Input System assigns its default UI actions during OnEnable.
            menuInput.AddComponent<InputSystemUIInputModule>();
        }
        menuInput.SetActive(true);
    }
}
