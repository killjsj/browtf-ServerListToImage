using HarmonyLib;
using LabApi.Events.CustomHandlers;
using LabApi.Loader.Features.Plugins;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Threading.Tasks;

namespace bruh_ServerInfoUpdater_plugin
{
    public class plugin : Plugin<pConfig>
    {
        public override string Name => "ServerInfoUpdater";

        public override string Description => "Just update to ui";

        public override string Author => "";

        public override Version RequiredApiVersion => LabApi.Features.LabApiProperties.CurrentVersion;

        public Harmony harmony { get; private set; }

        public override void Disable()
        {
            api.DeleteServer();
            CustomHandlersManager.UnregisterEventsHandler(eh);
            plug = null;
            harmony.UnpatchAll();
        }

        public override void Enable()
        {
            api.apiUrl = Config.TargetHttpListenerPrefix;
            api.GetNextID();
            harmony = new Harmony("NS_site27.plugin");
            harmony.PatchAll();
            CustomHandlersManager.RegisterEventsHandler(eh);
            plug = this;
        }
        public static plugin plug;
        public static UIApi api = new();
        public static EventHandler eh = new();
    }
    public class pConfig
    {
        public string TargetHttpListenerPrefix { get; set; } = "http://127.0.0.1:1234/";
        public float UpdateDelay{ get; set; } = 10;
        public int SmallestSize { get; set; } = 2;
    }
}
