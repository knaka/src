package main

import (
	"strings"
	"text/template"
)

// newTemplate parses text as the template name, with the functions that the templates call:
//
//   - join, strings.Join.
//   - comment, which turns text into lines of comment that start with the prefix, such as "//" or "///".
//   - include, which executes the template of a name with data to a string, to be piped to another function.
//   - indent, which puts n spaces before each line that is not empty.
func newTemplate(name, text string) *template.Template {
	t := template.New(name)
	t.Funcs(template.FuncMap{
		"join":    strings.Join,
		"comment": comment,
		"include": func(name string, data any) (string, error) {
			var b strings.Builder
			err := t.ExecuteTemplate(&b, name, data)
			return b.String(), err
		},
		"indent": indent,
	})
	return template.Must(t.Parse(text))
}

func comment(prefix, text string) string {
	lines := strings.Split(text, "\n")
	for i, line := range lines {
		line = strings.TrimRight(line, " \t")
		if line == "" {
			lines[i] = prefix
		} else {
			lines[i] = prefix + " " + line
		}
	}
	return strings.Join(lines, "\n")
}

func indent(n int, text string) string {
	pad := strings.Repeat(" ", n)
	lines := strings.Split(text, "\n")
	for i, line := range lines {
		if line != "" {
			lines[i] = pad + line
		}
	}
	return strings.Join(lines, "\n")
}
