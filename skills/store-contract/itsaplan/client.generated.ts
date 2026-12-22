export interface paths {
    "/issues/{issueId}": {
        parameters: {
            query?: never;
            header?: never;
            path?: never;
            cookie?: never;
        };
        /**
         * Get an issue
         * @description Get an issue by its numeric id.
         */
        get: operations["getIssuesByIssueId"];
        put?: never;
        post?: never;
        delete?: never;
        options?: never;
        head?: never;
        patch?: never;
        trace?: never;
    };
    "/issues/{issueId}/feed": {
        parameters: {
            query?: never;
            header?: never;
            path?: never;
            cookie?: never;
        };
        /**
         * Get an issue feed
         * @description Get an issue's activity feed: comments and change-log entries, newest first by default. A page holds top-level entries. Each comment comes with its replies, which have the parent id in replyToId.
         */
        get: operations["getIssuesByIssueIdFeed"];
        put?: never;
        post?: never;
        delete?: never;
        options?: never;
        head?: never;
        patch?: never;
        trace?: never;
    };
    "/projects/{projectKey}/documents": {
        parameters: {
            query?: never;
            header?: never;
            path?: never;
            cookie?: never;
        };
        /**
         * List a project's documents
         * @description List the document tree you can see, without content. q searches the Markdown.
         */
        get: operations["getProjectsByProjectKeyDocuments"];
        put?: never;
        post?: never;
        delete?: never;
        options?: never;
        head?: never;
        patch?: never;
        trace?: never;
    };
    "/projects/{projectKey}/documents/{documentId}": {
        parameters: {
            query?: never;
            header?: never;
            path?: never;
            cookie?: never;
        };
        /**
         * Get a document
         * @description Get a document you can see, with its Markdown content.
         */
        get: operations["getProjectsByProjectKeyDocumentsByDocumentId"];
        put?: never;
        post?: never;
        delete?: never;
        options?: never;
        head?: never;
        patch?: never;
        trace?: never;
    };
    "/issues/{issueId}/move": {
        parameters: {
            query?: never;
            header?: never;
            path?: never;
            cookie?: never;
        };
        get?: never;
        put?: never;
        /**
         * Move an issue to another project
         * @description Move an issue and its subtasks to another project in the same team. Each moved issue gets a new number. Its old identifier still resolves. Column, type, labels and custom fields are matched by name. Cycle, initiative and links to issues that stay behind are dropped.
         */
        post: operations["postIssuesByIssueIdMove"];
        delete?: never;
        options?: never;
        head?: never;
        patch?: never;
        trace?: never;
    };
}
export type webhooks = Record<string, never>;
export interface components {
    schemas: never;
    responses: never;
    parameters: never;
    requestBodies: never;
    headers: never;
    pathItems: never;
}
export type $defs = Record<string, never>;
export interface operations {
    getIssuesByIssueId: {
        parameters: {
            query?: never;
            header?: never;
            path: {
                issueId: string | number;
            };
            cookie?: never;
        };
        requestBody?: never;
        responses: {
            200: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        id: number;
                        projectId: number;
                        sequenceNumber: number;
                        identifier: string;
                        typeId: (number | null) | null;
                        initiative: ({
                            id: number;
                            title: string;
                            status: string;
                        } | null) | null;
                        cycle: ({
                            id: number;
                            name: string;
                            status: string;
                        } | null) | null;
                        assigneeUserId: (string | null) | null;
                        delegateUserId: (string | null) | null;
                        createdByUserId: (string | null) | null;
                        columnId: number;
                        parentId: (number | null) | null;
                        title: string;
                        description: string;
                        priority: (string | null) | null;
                        estimatePoints: (number | null) | null;
                        estimateMinutes: (number | null) | null;
                        loggedMinutes: number;
                        startDate: (string | null) | null;
                        dueDate: (string | null) | null;
                        position: number;
                        createdAt: string;
                        updatedAt: string;
                        archivedAt: (string | null) | null;
                        statusSince: string;
                        shareToken: (string | null) | null;
                        shareExtended: boolean;
                        shareExpiresAt: (string | null) | null;
                        labelIds: number[];
                        fieldValues: {
                            fieldId: number;
                            value: ((string | number | boolean) | null) | null;
                            valueEnd: (string | null) | null;
                            optionIds: number[];
                            userIds?: string[];
                        }[];
                        source: (string | null) | null;
                        fields: {
                            fieldId: number;
                            name: string;
                            fieldType: string;
                            value: ((string | number | boolean) | null) | null;
                            valueEnd: (string | null) | null;
                            optionIds: number[];
                            userIds?: string[];
                        }[];
                        links: {
                            id: number;
                            kind: "blocks" | "relates" | "duplicates";
                            direction: "outward" | "inward";
                            issue: {
                                id: number;
                                sequenceNumber: number;
                                identifier: string;
                                title: string;
                                columnId: number;
                                typeId: (number | null) | null;
                                assigneeUserId: (string | null) | null;
                                archived: boolean;
                                source: (string | null) | null;
                            };
                        }[];
                        watchers: {
                            userId: string;
                            name: string;
                            image: (string | null) | null;
                        }[];
                        parent: ({
                            id: number;
                            sequenceNumber: number;
                            identifier: string;
                            title: string;
                            columnId: number;
                            typeId: (number | null) | null;
                            assigneeUserId: (string | null) | null;
                            archived: boolean;
                            source: (string | null) | null;
                        } | null) | null;
                        subtasks: {
                            id: number;
                            sequenceNumber: number;
                            identifier: string;
                            title: string;
                            columnId: number;
                            typeId: (number | null) | null;
                            assigneeUserId: (string | null) | null;
                            archived: boolean;
                            source: (string | null) | null;
                        }[];
                        /** @description The issues above this one, from the top level down to its parent; empty for an issue with no parent. Subtasks nest at most 8 levels deep, so an issue with 7 ancestors cannot have subtasks. */
                        ancestors: {
                            id: number;
                            sequenceNumber: number;
                            identifier: string;
                            title: string;
                            columnId: number;
                            typeId: (number | null) | null;
                            assigneeUserId: (string | null) | null;
                            archived: boolean;
                            source: (string | null) | null;
                        }[];
                        checklists: {
                            id: number;
                            title: string;
                            position: number;
                            items: {
                                id: number;
                                content: string;
                                done: boolean;
                                position: number;
                            }[];
                        }[];
                        development: {
                            id: number;
                            provider: "github" | "gitlab" | "gitea" | "forgejo" | "bitbucket";
                            repository: string;
                            kind: "pull_request" | "branch";
                            number: (number | null) | null;
                            title: string;
                            url: (string | null) | null;
                            state: "open" | "merged" | "closed";
                            draft: boolean;
                            sourceBranch: (string | null) | null;
                            targetBranch: string;
                            headSha: (string | null) | null;
                            pipelineStatus: (("pending" | "running" | "success" | "failed" | "canceled" | "skipped") | null) | null;
                            pipelineUrl: (string | null) | null;
                            checkStatus: (("pending" | "running" | "success" | "failed" | "canceled" | "skipped") | null) | null;
                            checks: {
                                id: number;
                                name: string;
                                status: "pending" | "running" | "success" | "failed" | "canceled" | "skipped";
                                url: (string | null) | null;
                                updatedAt: string;
                            }[];
                            updatedAt: string;
                        }[];
                        repositoryIssue: ({
                            provider: "github" | "gitlab" | "gitea" | "forgejo" | "bitbucket";
                            repository: string;
                            number: number;
                            url: (string | null) | null;
                            state: "open" | "closed";
                            /** @description Address of the provider instance, such as https://github.com. */
                            baseUrl: string;
                            /** @description Whether a comment written here goes to the repository issue, for an author who connected their account on the host. */
                            pushComments: boolean;
                        } | null) | null;
                    };
                };
            };
            400: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            401: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            403: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            404: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
        };
    };
    getIssuesByIssueIdFeed: {
        parameters: {
            query?: {
                /** @description 1-100. Default 25. */
                limit?: string | number;
                /** @description nextCursor from the previous page. */
                cursor?: string;
                /** @description 'history' is the change log without time entries. Omit for all entries. */
                filter?: "comments" | "history" | "worklog";
                /** @description Default 'desc', newest first. */
                order?: "desc" | "asc";
            };
            header?: never;
            path: {
                issueId: string | number;
            };
            cookie?: never;
        };
        requestBody?: never;
        responses: {
            200: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        items: {
                            id: number;
                            issueId: number;
                            kind: string;
                            replyToId: (number | null) | null;
                            actorUserId: (string | null) | null;
                            actorName: (string | null) | null;
                            actorSource: (string | null) | null;
                            body: (string | null) | null;
                            action: (string | null) | null;
                            payload: {
                                subject?: {
                                    value: (string | null) | null;
                                    id?: ((number | string) | null) | null;
                                    stateType?: (string | null) | null;
                                    repo?: string;
                                    number?: number;
                                    date?: (string | null) | null;
                                };
                                from?: {
                                    value: (string | null) | null;
                                    id?: ((number | string) | null) | null;
                                    stateType?: (string | null) | null;
                                    repo?: string;
                                    number?: number;
                                    date?: (string | null) | null;
                                };
                                to?: {
                                    value: (string | null) | null;
                                    id?: ((number | string) | null) | null;
                                    stateType?: (string | null) | null;
                                    repo?: string;
                                    number?: number;
                                    date?: (string | null) | null;
                                };
                                title?: {
                                    value: (string | null) | null;
                                    id?: ((number | string) | null) | null;
                                    stateType?: (string | null) | null;
                                    repo?: string;
                                    number?: number;
                                    date?: (string | null) | null;
                                };
                                description?: {
                                    value: (string | null) | null;
                                    id?: ((number | string) | null) | null;
                                    stateType?: (string | null) | null;
                                    repo?: string;
                                    number?: number;
                                    date?: (string | null) | null;
                                };
                            };
                            createdAt: string;
                            editedAt: (string | null) | null;
                            reactions: {
                                emoji: string;
                                users: {
                                    id: string;
                                    name: string;
                                }[];
                            }[];
                            repositoryComment: ({
                                /**
                                 * @default github
                                 * @enum {string}
                                 */
                                provider: "github" | "gitlab" | "gitea" | "forgejo" | "bitbucket";
                                url: string;
                            } | null) | null;
                        }[];
                        nextCursor: ({
                            ts: string;
                            id: number;
                        } | null) | null;
                    };
                };
            };
            400: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            401: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            403: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            404: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
        };
    };
    getProjectsByProjectKeyDocuments: {
        parameters: {
            query?: {
                q?: string;
                /** @description 'true' lists archived documents instead of active ones. */
                archived?: "true" | "false";
            };
            header?: never;
            path: {
                projectKey: string;
            };
            cookie?: never;
        };
        requestBody?: never;
        responses: {
            200: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        id: number;
                        projectId: number;
                        parentId: (number | null) | null;
                        title: string;
                        icon: (string | null) | null;
                        metadata: {
                            [key: string]: unknown;
                        };
                        fullWidth: boolean;
                        isPrivate: boolean;
                        visibility: "public" | "private" | "restricted";
                        isLocked: boolean;
                        /** @description Shown on the Docs home to everyone in the project. */
                        isPinned: boolean;
                        pinPosition: (number | null) | null;
                        isFavorite: boolean;
                        archivedAt: (string | null) | null;
                        position: number;
                        version: number;
                        ownerUserId: (string | null) | null;
                        createdByUserId: (string | null) | null;
                        updatedByUserId: (string | null) | null;
                        createdAt: string;
                        updatedAt: string;
                    }[];
                };
            };
            400: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            401: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            403: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            404: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
        };
    };
    getProjectsByProjectKeyDocumentsByDocumentId: {
        parameters: {
            query?: never;
            header?: never;
            path: {
                projectKey: string;
                documentId: string | number;
            };
            cookie?: never;
        };
        requestBody?: never;
        responses: {
            200: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        id: number;
                        projectId: number;
                        parentId: (number | null) | null;
                        title: string;
                        icon: (string | null) | null;
                        metadata: {
                            [key: string]: unknown;
                        };
                        fullWidth: boolean;
                        isPrivate: boolean;
                        visibility: "public" | "private" | "restricted";
                        isLocked: boolean;
                        /** @description Shown on the Docs home to everyone in the project. */
                        isPinned: boolean;
                        pinPosition: (number | null) | null;
                        isFavorite: boolean;
                        archivedAt: (string | null) | null;
                        position: number;
                        version: number;
                        ownerUserId: (string | null) | null;
                        createdByUserId: (string | null) | null;
                        updatedByUserId: (string | null) | null;
                        createdAt: string;
                        updatedAt: string;
                        memberIds: string[];
                        content: string;
                        contentJson: ({
                            [key: string]: unknown;
                        } | null) | null;
                        shareToken: (string | null) | null;
                        shareExpiresAt: (string | null) | null;
                        shareIncludeChildren: boolean;
                        shareIncludeIssues: boolean;
                    };
                };
            };
            400: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            401: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            403: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            404: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
        };
    };
    postIssuesByIssueIdMove: {
        parameters: {
            query?: never;
            header?: never;
            path: {
                issueId: string | number;
            };
            cookie?: never;
        };
        requestBody: {
            content: {
                "application/json": {
                    /** @description Target project id from list_projects, in the same team. */
                    projectId: string | number;
                    /** @description Column id in the target project, from get_project. Omit to use the column with the same name or state type. */
                    columnId?: string | number;
                };
            };
        };
        responses: {
            200: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        id: number;
                        projectId: number;
                        sequenceNumber: number;
                        identifier: string;
                        typeId: (number | null) | null;
                        initiative: ({
                            id: number;
                            title: string;
                            status: string;
                        } | null) | null;
                        cycle: ({
                            id: number;
                            name: string;
                            status: string;
                        } | null) | null;
                        assigneeUserId: (string | null) | null;
                        delegateUserId: (string | null) | null;
                        createdByUserId: (string | null) | null;
                        columnId: number;
                        parentId: (number | null) | null;
                        title: string;
                        description: string;
                        priority: (string | null) | null;
                        estimatePoints: (number | null) | null;
                        estimateMinutes: (number | null) | null;
                        loggedMinutes: number;
                        startDate: (string | null) | null;
                        dueDate: (string | null) | null;
                        position: number;
                        createdAt: string;
                        updatedAt: string;
                        archivedAt: (string | null) | null;
                        statusSince: string;
                        shareToken: (string | null) | null;
                        shareExtended: boolean;
                        shareExpiresAt: (string | null) | null;
                        labelIds: number[];
                        fieldValues: {
                            fieldId: number;
                            value: ((string | number | boolean) | null) | null;
                            valueEnd: (string | null) | null;
                            optionIds: number[];
                            userIds?: string[];
                        }[];
                        source: (string | null) | null;
                    };
                };
            };
            400: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            401: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            403: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            404: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
            409: {
                headers: {
                    [name: string]: unknown;
                };
                content: {
                    "application/json": {
                        error: string;
                        code?: string;
                    };
                };
            };
        };
    };
}
