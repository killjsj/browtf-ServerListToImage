using HarmonyLib;
using LabApi.Events.Arguments.PlayerEvents;
using LabApi.Features.Console;
using LabApi.Features.Wrappers;
using MEC;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Threading.Tasks;

namespace bruh_ServerInfoUpdater_plugin
{
    public class EventHandler : LabApi.Events.CustomHandlers.CustomEventsHandler
    {
        public UIApi api => plugin.api;
        public override void OnServerShutdown() // no override
        {
            api.DeleteServer();
            if (handle.IsRunning) Timing.KillCoroutines(handle);
        }
        public override void OnServerWaitingForPlayers()
        {
            base.OnServerWaitingForPlayers();
            if (!handle.IsRunning) handle = Timing.RunCoroutine(time());
        }
        public override void OnServerRoundRestarted()
        {
            base.OnServerRoundRestarted();
            if (handle.IsRunning) Timing.KillCoroutines(handle);
        }
        public override void OnPlayerJoined(PlayerJoinedEventArgs ev)
        {
            base.OnPlayerJoined(ev);
            api.UpdateServerInfo();
        }
        public override void OnPlayerLeft(PlayerLeftEventArgs ev)
        {
            base.OnPlayerLeft(ev);
            api.UpdateServerInfo();
        }
        
        public CoroutineHandle handle;
        public IEnumerator<float> time()
        {
            while (!Round.IsRoundEnded)
            {
                try
                {
                    api.UpdateServerInfo();
                }catch(Exception e)
                {
                    Logger.Error($"Failed to sync data! e:{e}");
                }
                yield return Timing.WaitForSeconds(plugin.plug.Config.UpdateDelay);
            }
        }
    }
    [HarmonyLib.HarmonyPatch(typeof(IdleMode))]
    public static class IdleModePatch
    {
        [HarmonyPatch(
            "SetIdleMode",
            new Type[] { typeof(bool), typeof(bool) }
        )]
        [HarmonyPrefix]
        public static void Prefix(bool state, bool force)
        {
            if(ServerShutdown.ShutdownState == ServerShutdown.ServerShutdownState.NotInitiated)
                plugin.api.UpdateServerInfo(true, state);
        }
    }
}
