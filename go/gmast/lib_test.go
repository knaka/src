package gmast

import (
	"errors"
	"io/fs"
	"slices"
	"testing"
)

func TestPrint(t *testing.T) {
	doc, err := New("testdata/test.md")
	if err != nil {
		t.Fatal(err)
	}
	err = doc.Walk(func(kind string) {
		println("a7e9cc0", kind)
	})
	if err != nil {
		t.Fatal(err)
	}
}

func TestWalk(t *testing.T) {
	doc, err := New("testdata/test.md")
	if err != nil {
		t.Fatal(err)
	}
	var kinds []string
	err = doc.Walk(func(kind string) {
		kinds = append(kinds, kind)
	})
	if err != nil {
		t.Fatal(err)
	}
	// The front matter is taken by the Meta extension and leaves no node, and the table is parsed by the Table extension.
	expected := []string{
		"Document",
		"Heading", "Text",
		"Paragraph", "Text", "Emphasis", "Text", "Text", "Link", "Text", "Text",
		"List",
		"ListItem", "TextBlock", "Text",
		"ListItem", "TextBlock", "Text",
		"Table",
		"TableHeader", "TableCell", "Text", "TableCell", "Text",
		"TableRow", "TableCell", "Text", "TableCell", "Text",
	}
	if !slices.Equal(kinds, expected) {
		t.Errorf("doc.Walk() visited\n%q\nwant\n%q", kinds, expected)
	}
	if doc.Count != len(expected) {
		t.Errorf("doc.Count = %d after doc.Walk(), want %d", doc.Count, len(expected))
	}
}

func TestNewFailsOnMissingFile(t *testing.T) {
	_, err := New("testdata/missing.md")
	if !errors.Is(err, fs.ErrNotExist) {
		t.Errorf("New() error = %v, want fs.ErrNotExist", err)
	}
}
