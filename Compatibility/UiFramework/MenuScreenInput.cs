using UnityEngine;
using UnityEngine.EventSystems;
using UnityEngine.InputSystem.UI;

namespace UIFramework
{
    internal static class MenuScreenInput
    {
        private static GameObject ownedInput;

        internal static void Sync(GameObject window)
        {
            if (!window || !window.activeInHierarchy)
            {
                if (ownedInput && ownedInput.activeSelf) ownedInput.SetActive(false);
                return;
            }
            if (ownedInput && ownedInput.activeSelf)
            {
                if (EventSystem.m_EventSystems.Count > 1) ownedInput.SetActive(false);
                return;
            }
            if (EventSystem.current) return;
            if (!ownedInput)
            {
                var canvas = window.GetComponentInParent<Canvas>();
                if (!canvas || canvas.renderMode != RenderMode.ScreenSpaceOverlay) return;
                ownedInput = new GameObject("UiF Menu Input");
                ownedInput.SetActive(false);
                ownedInput.transform.SetParent(window.transform, false);
                ownedInput.AddComponent<EventSystem>();
                ownedInput.AddComponent<InputSystemUIInputModule>();
            }
            ownedInput.SetActive(true);
        }
    }
}
