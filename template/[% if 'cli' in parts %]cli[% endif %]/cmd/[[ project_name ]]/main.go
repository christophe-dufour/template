// The command-line tool.
package main

import (
	"flag"
	"fmt"
)

func main() {
	flag.Parse()
	fmt.Println(greeting(flag.Arg(0)))
}

// greeting greets name, or the world when it is empty.
func greeting(name string) string {
	if name == "" {
		name = "world"
	}
	return "Hello, " + name + "!"
}
