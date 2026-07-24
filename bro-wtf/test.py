import requests
import json

url = "http://127.0.0.1:1234/"

servers = [
    {
        "id": 1,
        "maxtps": 20,
        "tps": 15,
        "maxplayer": 100,
        "player": 30,
        "servername": "Lobby",
        "port": "25565",
    },
    {
        "id": 2,
        "maxtps": 20,
        "tps": 19,
        "maxplayer": 50,
        "player": 48,
        "servername": "Survival",
        "port": "25566",
    },
]

r = requests.post(
    url, data=json.dumps(servers), headers={"Content-Type": "application/json"}
)
print(r.text)
