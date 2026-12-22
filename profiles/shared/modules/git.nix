{ config, pkgs, ... }:

{
  programs.git = {
    enable = true;

    settings = {
      user = {
        name = "scclie";
        email = "git@sccl.cc";
        signingKey = "CF8645060B459DAFE7897056E75EFAEC7946D96A";
      };

      # i think the funniest part about signing my commits is that if i
      # accidentally commit some dumb shit i can amend it, force push it,
      # remove literally all mentions of it from my repo and if somebody
      # still has a copy of the original commit they can verify that i signed
      # "fix: fixed the fix fr this time" with the very same fucking key
      commit.gpgsign = true;

      init.defaultBranch = "main";
      pull.rebase = false;
      core.editor = "vim";

      credential."https://git.sccl.cc" = {
        username = "scclie";
        helper = "!f() { test \"$1\" = get && printf 'username=%s\\npassword=%s\\n' scclie \"$(cat /run/secrets/forgejo/api-token 2>/dev/null)\"; }; f";
      };

      alias = {
        st = "status";
        co = "checkout";
        br = "branch";
        ci = "commit";
        unstage = "reset HEAD --";
        last = "log -1 HEAD";
        visual = "log --graph --oneline --all";
      };
    };
  };
}
