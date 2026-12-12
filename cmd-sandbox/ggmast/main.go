package main

import "github.com/knaka/src/go/gmast"

func main() {
	doc, err := gmast.New("/Users/knaka/repos/github.com/knaka/src/go/gmast/testdata/test.md")
	if err != nil {
		panic("a06e152")
	}
	err = doc.Walk(func(kind string) {
		println("c2ca4a5", kind)
	})
	if err != nil {
		panic("b22c101")
	}
	println("925b2f5", doc.Count)
}
