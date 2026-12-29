using System;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Windows.Forms;
using System.Collections.Generic;

public static class SkillSetup
{
    static readonly string[] Folders = { ".agents", ".claude", ".cursor" };
    static readonly string[] Labels = {
        "Codex, GitHub Copilot, Gemini CLI and OpenCode",
        "Claude Code",
        "Cursor"
    };

    [STAThread]
    static void Main()
    {
        Application.EnableVisualStyles();
        Application.Run(CreateWindow());
    }

    public static Form CreateWindow()
    {
        var form = new Form {
            Text = "Windows Diagnostic Skills", Font = new Font("Segoe UI", 10),
            AutoScaleMode = AutoScaleMode.Dpi, AutoScaleDimensions = new SizeF(96,96),
            ClientSize = new Size(560, 365), StartPosition = FormStartPosition.CenterScreen,
            MaximizeBox = false, FormBorderStyle = FormBorderStyle.FixedDialog
        };
        form.Controls.Add(new Label { Text = "Choose where to install", Font = new Font("Segoe UI", 16, FontStyle.Bold),
            AutoSize = true, Left = 22, Top = 18 });
        form.Controls.Add(new Label { Left = 26, Top = 62, Size = new Size(510,50),
            Text = "Eight chat commands and one shared diagnostic skill for your account. Other agents may also read these folders." });
        var install = new Button { Text = "Install", Enabled = false, Left = 402, Top = 304, Width = 130, Height = 38 };
        var choices = new List<CheckBox>();
        for (int i = 0; i < Folders.Length; i++)
        {
            var option = new CheckBox { Left = 28, Top = 112 + 42*i, AutoSize = true,
                Text = Labels[i] + "    ~/"+Folders[i]+"/skills" };
            choices.Add(option);
            option.CheckedChanged += delegate { install.Enabled = choices.Any(c => c.Checked); };
            form.Controls.Add(option);
        }
        form.Controls.Add(new Label { Left = 26, Top = 250, Size = new Size(510,48),
            Text = "No scans or settings changes. Existing skills with different content will block installation." });
        var cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel, Left = 270, Top = 304, Width = 120, Height = 38 };
        form.Controls.AddRange(new Control[] {cancel, install});
        form.CancelButton = cancel;
        install.Click += delegate {
            try {
                var count = Install(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
                    choices.Select(c => c.Checked).ToArray());
                MessageBox.Show(form, (count == 0 ? "Already installed." : "Installed " + count + " skill folders.") +
                    "\nStart a new chat and ask for quick-start-optimize help.", form.Text);
                form.Close();
            } catch (Exception ex) {
                MessageBox.Show(form, ex.Message + "\nCheck the destination or use the manual ZIP.", form.Text,
                    MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        };
        return form;
    }

    static void CheckPath(string path)
    {
        try {
            if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0)
                throw new IOException("Linked path: " + path);
        } catch (FileNotFoundException) { }
          catch (DirectoryNotFoundException) { }
    }

    public static int Install(string home, bool[] selected)
    {
        if (!Path.IsPathRooted(home) || selected.Length != Folders.Length || !selected.Any(x => x))
            throw new ArgumentException("Choose an installation folder.");
        var pending = new Dictionary<string, byte[]>();
        var missing = new HashSet<string>();
        using (var zip = new ZipArchive(Assembly.GetExecutingAssembly().GetManifestResourceStream("skills.zip")))
        {
            for (int i = 0; i < selected.Length; i++)
            {
                if (!selected[i]) continue;
                var root = Path.Combine(home, Folders[i], "skills");
                CheckPath(Path.GetDirectoryName(root));
                CheckPath(root);
                foreach (var entry in zip.Entries)
                {
                    var parts = entry.FullName.Split('/');
                    if (parts.Length < 2 || parts.Any(p => !System.Text.RegularExpressions.Regex.IsMatch(p, @"^[a-zA-Z0-9_-]+(\.[a-zA-Z0-9]+)?$")))
                        throw new InvalidDataException("Unexpected archive path.");
                    var path = root;
                    foreach (var part in parts) {
                        path = Path.Combine(path, part);
                        CheckPath(path);
                    }
                    byte[] data;
                    using (var buffer = new MemoryStream())
                    using (var stream = entry.Open()) {
                        stream.CopyTo(buffer);
                        data = buffer.ToArray();
                    }
                    var folder = Path.Combine(root, parts[0]);
                    if (Directory.Exists(folder)) {
                        if (!File.Exists(path) || !File.ReadAllBytes(path).SequenceEqual(data))
                            throw new IOException("Existing skill differs or is incomplete: " + path);
                    } else {
                        if (File.Exists(folder)) throw new IOException("File blocks installation: " + folder);
                        missing.Add(folder);
                        pending.Add(path, data);
                    }
                }
            }
        }
        var created = new Stack<string>();
        var dirs = new Stack<string>();
        try {
            foreach (var file in pending.OrderBy(p => p.Key.EndsWith("SKILL.md"))) {
                var dir = Path.GetDirectoryName(file.Key);
                var parents = new Stack<string>();
                while (!Directory.Exists(dir)) {
                    parents.Push(dir);
                    dir = Path.GetDirectoryName(dir);
                }
                foreach (var parent in parents) {
                    Directory.CreateDirectory(parent);
                    dirs.Push(parent);
                }
                using (var output = new FileStream(file.Key, FileMode.CreateNew, FileAccess.Write)) {
                    created.Push(file.Key);
                    output.Write(file.Value, 0, file.Value.Length);
                }
            }
            return missing.Count;
        } catch {
            foreach (var file in created) try { File.Delete(file); } catch (IOException) { }
            foreach (var dir in dirs) try { Directory.Delete(dir); } catch (IOException) { }
            throw;
        }
    }
}
