import json
import urllib.request

DATA_URL = "https://s3.eu-west-1.amazonaws.com/hackajob-assets1.p.hackajob/challenges/football_session/football.json"


class Solution:

    def run(self, teamKey):
        #
        # Write your code below; return type and arguments should be according to the problem's requirements
        #

        with urllib.request.urlopen(DATA_URL) as response:
            season = json.load(response)

        goals = 0
        for round_ in season["rounds"]:
            for match in round_["matches"]:
                if match["team1"]["key"] == teamKey:
                    goals += match["score1"]
                elif match["team2"]["key"] == teamKey:
                    goals += match["score2"]

        return goals


if __name__ == "__main__":
    print(Solution().run("arsenal"))
