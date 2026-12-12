// Does test.
package gmast

import (
	"os"
	"sync"

	gm "github.com/yuin/goldmark"
	gmmeta "github.com/yuin/goldmark-meta"
	gmast "github.com/yuin/goldmark/ast"
	gmext "github.com/yuin/goldmark/extension"
	gmparser "github.com/yuin/goldmark/parser"
	gmtext "github.com/yuin/goldmark/text"
)

type Document struct {
	gmTree    gmast.Node
	gmContext gmparser.Context
	// Count is the number of nodes in the document, counted by New. Nothing changes a Document after New, so one may be read from several goroutines at once.
	Count int
}

// gmParser returns a Goldmark parser.
var gmParser = sync.OnceValue(func() gmparser.Parser {
	return gm.New(
		gm.WithExtensions(
			gmmeta.Meta, // Enable the `Meta` extension to parse metadata in the Markdown document
			gmext.Table,
		),
	).Parser()
})

func New(path string) (x Document, err error) {
	x.gmContext = gmparser.NewContext()
	md, err := os.ReadFile(path)
	if err != nil {
		return
	}
	x.gmTree = gmParser().Parse(gmtext.NewReader(md), gmparser.WithContext(x.gmContext))
	err = x.Walk(func(string) {
		x.Count++
	})
	return
}

// Walk calls cb with the kind of each node of the document, in document order.
func (doc *Document) Walk(cb func(string)) (err error) {
	err = gmast.Walk(doc.gmTree, func(node gmast.Node, entering bool) (gmast.WalkStatus, error) {
		if !entering {
			return gmast.WalkContinue, nil
		}
		cb(node.Kind().String())
		return gmast.WalkContinue, nil
	})
	return
}
