.PHONY: all pdf pdf-od site
all: pdf site

pdf pdf-od site:
	./compile.sh $@
