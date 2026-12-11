package main

import (
	"context"
	"encoding/json"
	"fmt"
	"regexp"

	"github.com/knaka/src/go/stdiorpc"
)

// greet returns a greeting to name.
func greet(name string) string {
	return fmt.Sprintf("Hello, %s!", name)
}

// namePattern is the pattern a name must match as a whole. The `pattern` tag of GreetParams.Name, which must be a literal, repeats it, and a test checks that the two agree.
const namePattern = "^[A-Z][a-z]+$"

var nameRE = regexp.MustCompile(namePattern)

// GreetParams are the parameters of greet.
type GreetParams struct {
	Name string `json:"name" description:"The name to greet: a capital letter followed by one or more lowercase letters." pattern:"^[A-Z][a-z]+$"`
}

// GreetResult is the result of greet.
type GreetResult struct {
	Message string `json:"message" description:"The greeting."`
}

// SchemaDescription describes GreetResult in its JSON Schema.
func (GreetResult) SchemaDescription() string { return "The result of greet." }

// The errors of greet.
var errInvalidName = stdiorpc.ErrorSpec{Code: 1, Message: "Not accepted as a name"}

// invalidNameError is the error for a name that does not match namePattern.
func invalidNameError(name string) *stdiorpc.Error {
	data, _ := json.Marshal(fmt.Sprintf("%q is not accepted as a name: it must match /%s/", name, namePattern))
	return &stdiorpc.Error{Code: errInvalidName.Code, Message: errInvalidName.Message, Data: data}
}

// greetChecked returns a greeting to params.Name, which must match namePattern.
func greetChecked(_ context.Context, params GreetParams) (GreetResult, error) {
	if !nameRE.MatchString(params.Name) {
		return GreetResult{}, invalidNameError(params.Name)
	}
	return GreetResult{Message: greet(params.Name)}, nil
}
